import 'package:material_ui/material_ui.dart';

import 'models/nutrition_models.dart';
import 'screens/insights_screen.dart';
import 'screens/log_meal_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/today_screen.dart';
import 'services/nutrition_store.dart';
import 'theme/app_haptics.dart';
import 'theme/app_theme.dart';
import 'widgets/adaptive_layout.dart';
import 'widgets/barcode_scanner_sheet.dart';
import 'widgets/meal_photo_sheet.dart';
import 'widgets/motion/shared_axis_switcher.dart';
import 'widgets/past_data_sheet.dart';
import 'widgets/restore_sheet.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = NutritionStore();
  await store.initialize();
  runApp(TheWongNutritionApp(store: store));
}

class TheWongNutritionApp extends StatelessWidget {
  const TheWongNutritionApp({
    super.key,
    required this.store,
    this.useGoogleFonts = true,
  });

  final NutritionStore store;
  final bool useGoogleFonts;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'The Wong Nutrition',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(useGoogleFonts: useGoogleFonts),
      darkTheme: AppTheme.dark(useGoogleFonts: useGoogleFonts),
      themeMode: ThemeMode.system,
      home: AppShell(store: store),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.store});
  final NutritionStore store;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// One key per tab, so a screen keeps its state when the window is resized
  /// and the shell swaps between the bottom bar and the rail.
  final List<GlobalKey> _screenKeys = List.generate(4, (_) => GlobalKey());

  int _tabIndex = 0;
  late MealType _activeMealType;

  @override
  void initState() {
    super.initState();
    _activeMealType = _mealForCurrentTime();
    widget.store.signInNotice.addListener(_showSignInNotice);
    widget.store.restore.pendingOffer.addListener(_showRestoreOffer);
    widget.store.pastData.pending.addListener(_showPastData);
  }

  @override
  void dispose() {
    widget.store.signInNotice.removeListener(_showSignInNotice);
    widget.store.restore.pendingOffer.removeListener(_showRestoreOffer);
    widget.store.pastData.pending.removeListener(_showPastData);
    super.dispose();
  }

  /// Asks, after a sign-in that found past data in the Google account,
  /// whether to restore it or start fresh.
  void _showPastData() {
    final summary = widget.store.pastData.pending.value;
    if (summary == null || !mounted) return;
    widget.store.pastData.clearPending();
    showPastDataSheet(context, widget.store, summary: summary);
  }

  /// Says once, after a sign-in, what the account already holds.
  void _showSignInNotice() {
    final notice = widget.store.signInNotice.value;
    if (notice == null || !mounted) return;
    widget.store.signInNotice.value = null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(notice)));
  }

  /// Offers to restore when a sign-in found a Drive backup with records
  /// the account lacks.
  void _showRestoreOffer() {
    final offer = widget.store.restore.pendingOffer.value;
    if (offer == null || !mounted) return;
    widget.store.restore.clearPendingOffer();
    showRestoreSheet(context, widget.store, offer: offer);
  }

  MealType _mealForCurrentTime() {
    final h = DateTime.now().hour;
    if (h < 11) return MealType.breakfast;
    if (h < 15) return MealType.lunch;
    if (h < 21) return MealType.dinner;
    return MealType.snack;
  }

  void _openLogForMeal(MealType type) {
    setState(() {
      _activeMealType = type;
      _tabIndex = 1;
    });
  }

  Future<void> _openBarcodeSheet(MealType type) async {
    final result =
        await showModalBottomSheet<({List<MacroAlert> alerts, MealType mealType})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: context.colors.surface,
      builder: (_) => BarcodeScannerSheet(
        store: widget.store,
        initialMealType: type,
      ),
    );
    if (!mounted || result == null) return;
    _notifyAlerts(
      result.alerts,
      fallback: 'Logged scanned item to ${result.mealType.label}.',
    );
  }

  Future<void> _openPhotoSheet(MealType type) async {
    final result =
        await showModalBottomSheet<({List<MacroAlert> alerts, MealType mealType})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: context.colors.surface,
      builder: (_) => MealPhotoSheet(
        store: widget.store,
        initialMealType: type,
      ),
    );
    if (!mounted || result == null) return;
    _notifyAlerts(
      result.alerts,
      fallback: 'Logged meal photo to ${result.mealType.label}.',
    );
  }

  void _notifyAlerts(List<MacroAlert> alerts, {required String fallback}) {
    final exceeded = alerts.where((a) => a.severity == 'exceeded').toList();
    final msg = exceeded.isNotEmpty
        ? exceeded.first.message
        : (alerts.isNotEmpty ? alerts.first.message : fallback);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: TextStyle(
            color: exceeded.isNotEmpty
                ? context.colors.onDangerContainer
                : context.colors.textPrimary,
          ),
        ),
        backgroundColor: exceeded.isNotEmpty ? context.colors.dangerContainer : null,
      ),
    );
  }

  void _openQuickAddMenu() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: context.colors.surface,
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Quick Log',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: Icon(Icons.qr_code_scanner_rounded, color: context.colors.accent),
                title: const Text('Scan Barcode'),
                subtitle: const Text('Lookup Singapore & global packaged products'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openBarcodeSheet(_activeMealType);
                },
              ),
              ListTile(
                leading: Icon(Icons.camera_alt_outlined, color: context.colors.protein),
                title: const Text('Log Meal by Photo'),
                subtitle: const Text('Snap or upload a meal photo with SG FoodID match'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openPhotoSheet(_activeMealType);
                },
              ),
              ListTile(
                leading: Icon(Icons.search_rounded, color: context.colors.carbs),
                title: const Text('Search SG FoodID & Global Foods'),
                subtitle: const Text('Hawker dishes, kopitiam drinks & saved foods'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openLogForMeal(_activeMealType);
                },
              ),
              ListTile(
                leading: Icon(Icons.water_drop_rounded, color: context.colors.protein),
                title: const Text('Add 250 ml Water'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final ok = await widget.store.addWater(250);
                  if (!mounted || !ok) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Added 250 ml water.')),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectTab(int index) {
    if (index == _tabIndex) return;
    AppHaptics.selection();
    setState(() => _tabIndex = index);
  }

  Widget _todayIcon({required bool selected, required int alertCount}) {
    return Badge(
      isLabelVisible: alertCount > 0,
      label: Text('$alertCount'),
      backgroundColor: context.colors.dangerContainer,
      textColor: context.colors.onDangerContainer,
      child: Icon(
        selected ? Icons.calendar_today_rounded : Icons.calendar_today_outlined,
        color: selected ? context.colors.accent : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = AdaptiveLayoutInfo.of(context);

    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final screens = [
          TodayScreen(
            key: _screenKeys[0],
            store: widget.store,
            onOpenLog: _openLogForMeal,
            onOpenBarcode: _openBarcodeSheet,
            onOpenPhoto: _openPhotoSheet,
          ),
          LogMealScreen(
            key: _screenKeys[1],
            store: widget.store,
            initialMealType: _activeMealType,
            onOpenBarcode: _openBarcodeSheet,
            onOpenPhoto: _openPhotoSheet,
            onDone: () => setState(() => _tabIndex = 0),
          ),
          InsightsScreen(key: _screenKeys[2], store: widget.store),
          ProfileScreen(key: _screenKeys[3], store: widget.store),
        ];

        final alertBadgeCount = widget.store.activeAlerts.length;
        // Tabs slide along the navigation's own axis: sideways above the
        // bottom bar, vertically beside the rail.
        final activeScreen = SharedAxisSwitcher(
          index: _tabIndex,
          axis: layout.useNavigationRail ? Axis.vertical : Axis.horizontal,
          child: screens[_tabIndex],
        );

        // Medium (unfolded foldable / landscape phone) & Expanded (tablet / desktop):
        // Material 3 NavigationRail on left + spacious adaptive content canvas.
        if (layout.useNavigationRail) {
          return Material(
            color: context.colors.background,
            child: Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    border: Border(right: BorderSide(color: context.colors.border)),
                  ),
                  child: SafeArea(
                    right: false,
                    child: LayoutBuilder(
                      builder: (context, railConstraints) {
                        return SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: railConstraints.maxHeight,
                            ),
                            child: IntrinsicHeight(
                              child: NavigationRail(
                                backgroundColor: Colors.transparent,
                                indicatorColor: context.colors.accentSoft,
                                extended: layout.useExtendedRail,
                                labelType: layout.useExtendedRail
                                    ? NavigationRailLabelType.none
                                    : NavigationRailLabelType.all,
                                selectedIndex: _tabIndex,
                                onDestinationSelected: _selectTab,
                                leading: Padding(
                                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                                  child: layout.useExtendedRail
                                      ? FilledButton.icon(
                                          onPressed: _openQuickAddMenu,
                                          icon: const Icon(Icons.add_rounded),
                                          label: const Text('Quick Log'),
                                        )
                                      : FloatingActionButton(
                                          elevation: 0,
                                          tooltip: 'Quick log food, barcode, or photo',
                                          backgroundColor: context.colors.accent,
                                          foregroundColor: context.colors.onAccent,
                                          onPressed: _openQuickAddMenu,
                                          child: const Icon(Icons.add_rounded, size: 26),
                                        ),
                                ),
                                destinations: [
                                  NavigationRailDestination(
                                    icon: _todayIcon(
                                      selected: false,
                                      alertCount: alertBadgeCount,
                                    ),
                                    selectedIcon: _todayIcon(
                                      selected: true,
                                      alertCount: alertBadgeCount,
                                    ),
                                    label: const Text('Today'),
                                  ),
                                  NavigationRailDestination(
                                    icon: const Icon(Icons.restaurant_menu_outlined),
                                    selectedIcon: Icon(
                                      Icons.restaurant_menu_rounded,
                                      color: context.colors.accent,
                                    ),
                                    label: const Text('Log'),
                                  ),
                                  NavigationRailDestination(
                                    icon: const Icon(Icons.bar_chart_outlined),
                                    selectedIcon: Icon(
                                      Icons.bar_chart_rounded,
                                      color: context.colors.accent,
                                    ),
                                    label: const Text('Insights'),
                                  ),
                                  NavigationRailDestination(
                                    icon: const Icon(Icons.person_outline_rounded),
                                    selectedIcon: Icon(
                                      Icons.person_rounded,
                                      color: context.colors.accent,
                                    ),
                                    label: const Text('Profile'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Expanded(
                  child: Scaffold(
                    backgroundColor: context.colors.background,
                    body: SafeArea(
                      left: false,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1120),
                          child: activeScreen,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        // Compact (portrait phones & foldable cover display):
        // Material 3 bottom NavigationBar + anchored FAB on Today & Insights.
        final showFab = _tabIndex == 0 || _tabIndex == 2;
        return Scaffold(
          backgroundColor: context.colors.background,
          body: SafeArea(child: activeScreen),
          floatingActionButton: showFab
              ? FloatingActionButton(
                  tooltip: 'Quick log food, barcode, or photo',
                  backgroundColor: context.colors.accent,
                  foregroundColor: context.colors.onAccent,
                  onPressed: _openQuickAddMenu,
                  child: const Icon(Icons.add_rounded, size: 28),
                )
              : null,
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: context.colors.surface,
              border: Border(top: BorderSide(color: context.colors.border)),
            ),
            child: NavigationBar(
              height: 68,
              backgroundColor: Colors.transparent,
              indicatorColor: context.colors.accentSoft,
              selectedIndex: _tabIndex,
              onDestinationSelected: _selectTab,
              destinations: [
                NavigationDestination(
                  icon: _todayIcon(selected: false, alertCount: alertBadgeCount),
                  selectedIcon: _todayIcon(selected: true, alertCount: alertBadgeCount),
                  label: 'Today',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.restaurant_menu_outlined),
                  selectedIcon: Icon(
                    Icons.restaurant_menu_rounded,
                    color: context.colors.accent,
                  ),
                  label: 'Log',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.bar_chart_outlined),
                  selectedIcon: Icon(
                    Icons.bar_chart_rounded,
                    color: context.colors.accent,
                  ),
                  label: 'Insights',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(
                    Icons.person_rounded,
                    color: context.colors.accent,
                  ),
                  label: 'Profile',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
