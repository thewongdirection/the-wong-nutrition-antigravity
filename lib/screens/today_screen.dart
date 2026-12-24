import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/nutrition_models.dart';
import '../services/nutrition_store.dart';
import '../theme/app_haptics.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/calorie_figures.dart';
import '../widgets/macro_charts.dart';
import '../widgets/macro_ring.dart';
import '../widgets/meal_entry_card.dart';
import '../widgets/motion/staggered_entrance.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({
    super.key,
    required this.store,
    required this.onOpenLog,
    required this.onOpenBarcode,
    required this.onOpenPhoto,
  });

  final NutritionStore store;
  final ValueChanged<MealType> onOpenLog;
  final ValueChanged<MealType> onOpenBarcode;
  final ValueChanged<MealType> onOpenPhoto;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> with WidgetsBindingObserver {
  bool _showWeekly = false;

  /// How often, while Today is on screen, the store is asked whether the
  /// burned calories are due for another read (it reads at most every 15
  /// minutes).
  static const Duration _burnedCheckEvery = Duration(minutes: 1);
  Timer? _burnedTimer;

  static const String _expandedMealsStorageId = 'today.expandedMeals';

  /// Meal groups opened by the person. Kept here rather than in each group
  /// so the choice survives a layout change (fold, rotate, resize), and in
  /// page storage so it survives a visit to another tab, such as Log.
  late final Set<MealType> _expandedMeals;

  @override
  void initState() {
    super.initState();
    final stored = PageStorage.maybeOf(context)?.readState(
      context,
      identifier: _expandedMealsStorageId,
    );
    _expandedMeals = {...?(stored as Set<MealType>?)};
    WidgetsBinding.instance.addObserver(this);
    _watchBurned(force: false);
  }

  /// Reads the burned calories now and keeps them fresh while Today shows.
  void _watchBurned({required bool force}) {
    unawaited(widget.store.refreshBurned(force: force));
    _burnedTimer?.cancel();
    _burnedTimer = Timer.periodic(
      _burnedCheckEvery,
      (_) => unawaited(widget.store.refreshBurned()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _watchBurned(force: true);
      unawaited(widget.store.healthWrite.retryWaiting());
    } else {
      _burnedTimer?.cancel();
      _burnedTimer = null;
    }
  }

  @override
  void dispose() {
    _burnedTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _toggleMeal(MealType mealType) {
    AppHaptics.selection();
    setState(() {
      if (!_expandedMeals.remove(mealType)) _expandedMeals.add(mealType);
    });
    PageStorage.maybeOf(context)?.writeState(
      context,
      Set<MealType>.of(_expandedMeals),
      identifier: _expandedMealsStorageId,
    );
  }

  MealType _defaultMealForNow() {
    final h = DateTime.now().hour;
    if (h < 11) return MealType.breakfast;
    if (h < 15) return MealType.lunch;
    if (h < 21) return MealType.dinner;
    return MealType.snack;
  }

  bool get _isViewingToday {
    final todayKey = InputSanitizer.formatDateKey(DateTime.now());
    return widget.store.selectedDateKey == todayKey;
  }

  @override
  Widget build(BuildContext context) {
    final layout = AdaptiveLayoutInfo.of(context);
    final store = widget.store;
    final profile = store.profile;
    final daily = store.selectedDayTotals;
    final weekly = store.currentWeekTotals;
    final totals = _showWeekly ? weekly : daily;
    final budget = _showWeekly
        ? store.currentWeekBudget
        : store.selectedDayBudget;
    final proGoal = _showWeekly
        ? profile.weeklyProteinGoal
        : profile.dailyProteinGoal;
    final carbGoal = _showWeekly
        ? profile.weeklyCarbsGoal
        : profile.dailyCarbsGoal;
    final fatGoal = _showWeekly ? profile.weeklyFatGoal : profile.dailyFatGoal;

    final waterMl = store.selectedDayWaterMl;
    final waterGoalMl = profile.dailyWaterMlGoal;
    final waterDots = ((waterMl / (waterGoalMl <= 0 ? 2500 : waterGoalMl)) * 8)
        .round()
        .clamp(0, 8);
    final activeAlerts = store.activeAlerts;
    final latestMetric = store.latestBodyMetric;
    final dateFmt = DateFormat('EEE, MMM d');
    final numFmt = NumberFormat('#,###');

    final alertsColumn = activeAlerts.isEmpty
        ? const SizedBox.shrink()
        : Column(
            children: [
              for (final alert in activeAlerts.take(2))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: alert.severity == 'exceeded'
                          ? context.colors.dangerSoft
                          : context.colors.warning.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color:
                            (alert.severity == 'exceeded'
                                    ? context.colors.danger
                                    : context.colors.warning)
                                .withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          alert.severity == 'exceeded'
                              ? Icons.notifications_active_rounded
                              : Icons.warning_amber_rounded,
                          size: 18,
                          color: alert.severity == 'exceeded'
                              ? context.colors.danger
                              : context.colors.warning,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            alert.message,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Dismiss alert',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          onPressed: () => store.dismissAlert(alert),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );

    final waterSummary = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.water_drop_rounded,
                size: 16,
                color: context.colors.protein,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Water Intake',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.colors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${(waterMl / 1000).toStringAsFixed(2)} / ${(waterGoalMl / 1000).toStringAsFixed(1)} L',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 8),
          // One row that shrinks to fit a narrow pane instead of wrapping.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < 8; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _WaterDrop(filled: i < waterDots),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    final waterControls = <Widget>[
      if (waterMl >= 250)
        IconButton(
          tooltip: 'Remove 250 ml',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () => store.addWater(-250),
          icon: Icon(
            Icons.remove_rounded,
            color: context.colors.textSecondary,
            size: 20,
          ),
        ),
      IconButton.filledTonal(
        tooltip: 'Add 250 ml water',
        onPressed: () {
          AppHaptics.confirm();
          store.addWater(250);
        },
        style: IconButton.styleFrom(
          backgroundColor: context.colors.surfaceElevated,
          foregroundColor: context.colors.textPrimary,
          minimumSize: const Size(48, 48),
        ),
        icon: const Icon(Icons.add_rounded),
      ),
    ];

    final primaryPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!layout.useTwoPane && activeAlerts.isNotEmpty) alertsColumn,
        // Hero Calorie & Macro Card with Daily/Weekly Toggle
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
            child: Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Text(
                        _showWeekly ? 'Weekly Budget' : 'Daily Intake',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: context.colors.textSecondary,
                        ),
                      ),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Daily')),
                          ButtonSegment(value: true, label: Text('Weekly')),
                        ],
                        selected: {_showWeekly},
                        showSelectedIcon: false,
                        onSelectionChanged: (s) =>
                            setState(() => _showWeekly = s.first),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                CalorieRing(
                  consumed: budget.eaten,
                  goal: budget.goal,
                  burnedCredit: budget.credit,
                  periodLabel: _showWeekly ? 'week' : 'today',
                ),
                const SizedBox(height: 14),
                CalorieFigures(
                  budget: budget,
                  status: store.burned.status,
                  onAllowActivityData: () =>
                      unawaited(store.allowActivityData()),
                ),
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: MacroRing(
                        label: 'Protein',
                        consumed: totals.proteinG,
                        goal: proGoal,
                        color: context.colors.protein,
                      ),
                    ),
                    Expanded(
                      child: MacroRing(
                        label: 'Carbs',
                        consumed: totals.carbsG,
                        goal: carbGoal,
                        color: context.colors.carbs,
                      ),
                    ),
                    Expanded(
                      child: MacroRing(
                        label: 'Fat',
                        consumed: totals.fatG,
                        goal: fatGoal,
                        color: context.colors.fat,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // 1-Tap Quick Actions Bar
        Row(
          children: [
            Expanded(
              child: _QuickActionTile(
                icon: Icons.qr_code_scanner_rounded,
                label: 'Barcode',
                color: context.colors.accent,
                onTap: () => widget.onOpenBarcode(_defaultMealForNow()),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _QuickActionTile(
                icon: Icons.camera_alt_outlined,
                label: 'Meal Photo',
                color: context.colors.protein,
                onTap: () => widget.onOpenPhoto(_defaultMealForNow()),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _QuickActionTile(
                icon: Icons.search_rounded,
                label: 'SG FoodID',
                color: context.colors.carbs,
                onTap: () => widget.onOpenLog(_defaultMealForNow()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Water Intake Card
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                // On one-column screens the controls sit at the start, clear
                // of the floating add button in the bottom corner.
                if (layout.sizeClass == WindowSizeClass.compact) ...[
                  ...waterControls,
                  const SizedBox(width: 14),
                  waterSummary,
                ] else ...[
                  waterSummary,
                  ...waterControls,
                ],
              ],
            ),
          ),
        ),
        if (latestMetric != null) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 14,
                runSpacing: 8,
                children: [
                  _MiniMetric(
                    label: 'Weight',
                    value: '${latestMetric.weightKg.toStringAsFixed(1)} kg',
                  ),
                  _MiniMetric(
                    label: 'Body Fat',
                    value: latestMetric.bodyFatPct > 0
                        ? '${latestMetric.bodyFatPct.toStringAsFixed(1)}%'
                        : '—',
                  ),
                  _MiniMetric(
                    label: 'Active',
                    value: '${latestMetric.activeCaloriesKcal.round()} kcal',
                  ),
                  _MiniMetric(
                    label: 'Steps',
                    value: numFmt.format(latestMetric.steps),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    final secondaryPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (layout.useTwoPane && activeAlerts.isNotEmpty) alertsColumn,
        // The day's total drops under the title when both do not fit on one
        // line (large text on a narrow screen).
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              _isViewingToday
                  ? "Today's Meals"
                  : 'Meals · ${dateFmt.format(store.selectedDate)}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              '${numFmt.format(daily.calories.round())} kcal',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (int i = 0; i < MealType.values.length; i++)
          StaggeredEntrance(
            index: i + 1,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _MealSection(
                mealType: MealType.values[i],
                entries: store.selectedDayMeals
                    .where((e) => e.mealType == MealType.values[i])
                    .toList(),
                expanded: _expandedMeals.contains(MealType.values[i]),
                onToggle: () => _toggleMeal(MealType.values[i]),
                onAdd: () => widget.onOpenLog(MealType.values[i]),
                onDelete: store.deleteMeal,
              ),
            ),
          ),
      ],
    );

    final listView = ListView(
      padding: layout.pagePadding,
      children: [
        // Header
        Row(
          children: [
            const Expanded(
              child: Text(
                'The Wong Nutrition',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _SyncStatusPill(store: store),
          ],
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Previous day',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: EdgeInsets.zero,
              onPressed: () => store.selectDate(
                DateTime(
                  store.selectedDate.year,
                  store.selectedDate.month,
                  store.selectedDate.day - 1,
                ),
              ),
              icon: Icon(
                Icons.chevron_left_rounded,
                size: 20,
                color: context.colors.textSecondary,
              ),
            ),
            Flexible(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => store.selectDate(DateTime.now()),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 10,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      dateFmt.format(store.selectedDate),
                      style: TextStyle(
                        fontSize: 13.5,
                        color: context.colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next day',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: EdgeInsets.zero,
              onPressed: () => store.selectDate(
                DateTime(
                  store.selectedDate.year,
                  store.selectedDate.month,
                  store.selectedDate.day + 1,
                ),
              ),
              icon: Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ),
        if (store.popupFallbackNeeded) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.colors.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: context.colors.warning.withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.open_in_new_rounded,
                  color: context.colors.warning,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Sign-in popups can be blocked inside embedded previews. Open the app URL directly in a browser tab to sign in with Google.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        AdaptiveTwoPane(
          info: layout,
          primaryFlex: 11,
          secondaryFlex: 10,
          verticalSpacing: 20,
          primary: StaggeredEntrance(index: 0, child: primaryPane),
          secondary: secondaryPane,
        ),
      ],
    );

    if (!store.healthConnect.isNativeAndroid) {
      return listView;
    }

    return RefreshIndicator(
      color: context.colors.accent,
      onRefresh: () async {
        await store.syncHealthConnect();
        await store.refreshBurned(force: true);
      },
      child: listView,
    );
  }
}

class _SyncStatusPill extends StatelessWidget {
  const _SyncStatusPill({required this.store});
  final NutritionStore store;

  @override
  Widget build(BuildContext context) {
    final isSynced = store.syncStatus == SyncStatus.synced;
    final isSyncing = store.syncStatus == SyncStatus.syncing;
    final color = isSynced
        ? context.colors.accent
        : (store.syncStatus == SyncStatus.error
              ? context.colors.danger
              : context.colors.textSecondary);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            if (!store.isSignedIn) {
              store.signInWithGoogle();
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isSynced
                  ? context.colors.accentSoft
                  : context.colors.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: isSynced
                    ? context.colors.accent.withValues(alpha: 0.35)
                    : context.colors.border,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isSynced
                      ? Icons.cloud_done_outlined
                      : (isSyncing
                            ? Icons.sync_rounded
                            : Icons.cloud_off_outlined),
                  size: 16,
                  color: color,
                ),
                const SizedBox(width: 6),
                Text(
                  isSynced ? 'Synced' : (isSyncing ? 'Syncing' : 'Sign In'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isSynced
                        ? context.colors.accent
                        : context.colors.textPrimary,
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

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  /// Inner width under which the icon sits above the label.
  static const double _stackBelowWidth = 104;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: context.colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            // Side by side when there is room; stacked in a narrow pane so
            // the label is never cut short.
            child: LayoutBuilder(
              builder: (context, constraints) {
                final glyph = Icon(icon, size: 17, color: color);
                final text = Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                );
                final fitted = FittedBox(fit: BoxFit.scaleDown, child: text);
                if (constraints.maxWidth < _stackBelowWidth) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [glyph, const SizedBox(height: 4), fitted],
                  );
                }
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    glyph,
                    const SizedBox(width: 6),
                    Flexible(child: fitted),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: context.colors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

/// One meal of the day: a header with its total that opens and closes the
/// foods logged to it. Closed, it shows the first two food names on one line.
class _MealSection extends StatelessWidget {
  const _MealSection({
    required this.mealType,
    required this.entries,
    required this.expanded,
    required this.onToggle,
    required this.onAdd,
    required this.onDelete,
  });

  final MealType mealType;
  final List<MealEntry> entries;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onAdd;
  final ValueChanged<MealEntry> onDelete;

  Color _tint(AppColors colors) {
    switch (mealType) {
      case MealType.breakfast:
        return colors.protein;
      case MealType.lunch:
        return colors.carbs;
      case MealType.dinner:
        return colors.accent;
      case MealType.snack:
        return colors.fat;
    }
  }

  IconData get _icon {
    switch (mealType) {
      case MealType.breakfast:
        return Icons.wb_twilight_rounded;
      case MealType.lunch:
        return Icons.wb_sunny_rounded;
      case MealType.dinner:
        return Icons.nightlight_round;
      case MealType.snack:
        return Icons.cookie_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tint = _tint(colors);
    final totalKcal = entries.fold<double>(0, (sum, e) => sum + e.calories).round();
    final isEmpty = entries.isEmpty;
    final state = isEmpty ? 'nothing logged, tap to add' : (expanded ? 'expanded' : 'collapsed');

    final header = Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              // With nothing to show or hide, the header adds a food instead.
              onTap: isEmpty ? onAdd : onToggle,
              child: Semantics(
                button: true,
                label: '${mealType.label}, $totalKcal kcal, $state',
                excludeSemantics: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Icon(_icon, size: 18, color: tint),
                      const SizedBox(width: 8),
                      // The total drops under the name when both do not fit
                      // on one line (large text on a narrow screen).
                      Expanded(
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text(
                              mealType.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              '$totalKcal kcal',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: AnimatedRotation(
                            turns: expanded ? 0.5 : 0,
                            duration: AppMotion.duration(context, AppMotion.short),
                            curve: AppMotion.emphasized,
                            child: Icon(
                              Icons.expand_more_rounded,
                              size: 20,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Add to ${mealType.label}',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: onAdd,
          icon: Icon(Icons.add_circle_outline_rounded, size: 22, color: colors.accent),
        ),
      ],
    );

    final Widget body;
    if (isEmpty) {
      body = Material(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onAdd,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Text(
              'Nothing logged yet. Tap to add.',
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
          ),
        ),
      );
    } else if (expanded) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MealEntryCard(
                key: ValueKey<String>(entry.id),
                entry: entry,
                tint: tint,
                onDelete: () => onDelete(entry),
              ),
            ),
        ],
      );
    } else {
      body = Padding(
        // Lines the preview up with the meal's name, past the header icon.
        padding: const EdgeInsets.only(left: 26, right: 48),
        child: Text(
          entries.take(2).map((e) => e.foodName).join(', '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        // AnimatedSize cannot run with a zero duration, so with reduce
        // motion on the group simply changes size at once.
        if (AppMotion.reduced(context))
          body
        else
          AnimatedSize(
            duration: AppMotion.medium,
            curve: AppMotion.emphasized,
            alignment: Alignment.topCenter,
            child: body,
          ),
      ],
    );
  }
}

/// One of the water card's eight drops; it pops when it fills.
class _WaterDrop extends StatelessWidget {
  const _WaterDrop({required this.filled});

  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedScale(
      scale: filled ? 1 : 0.8,
      duration: AppMotion.duration(context, AppMotion.playful),
      curve: AppMotion.spring,
      child: AnimatedSwitcher(
        duration: AppMotion.duration(context, AppMotion.short),
        child: Icon(
          filled ? Icons.water_drop_rounded : Icons.water_drop_outlined,
          key: ValueKey<bool>(filled),
          size: 16,
          color: filled ? colors.protein : colors.textMuted,
        ),
      ),
    );
  }
}
