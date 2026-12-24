import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/nutrition_models.dart';
import '../services/nutrition_store.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/macro_charts.dart';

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

class _TodayScreenState extends State<TodayScreen> {
  bool _showWeekly = false;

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
    final calGoal = _showWeekly ? profile.weeklyCalorieGoal : profile.dailyCalorieGoal;
    final proGoal = _showWeekly ? profile.weeklyProteinGoal : profile.dailyProteinGoal;
    final carbGoal = _showWeekly ? profile.weeklyCarbsGoal : profile.dailyCarbsGoal;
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
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: alert.severity == 'exceeded'
                          ? context.colors.dangerSoft
                          : context.colors.warning.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: (alert.severity == 'exceeded'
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
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Dismiss alert',
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          onPressed: () => store.dismissAlert(alert),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );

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
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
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
                  consumed: totals.calories,
                  goal: calGoal,
                  periodLabel: _showWeekly ? 'week' : 'today',
                ),
                const SizedBox(height: 20),
                MacroProgressRow(
                  label: 'Protein',
                  consumed: totals.proteinG,
                  goal: proGoal,
                  color: context.colors.protein,
                ),
                const SizedBox(height: 12),
                MacroProgressRow(
                  label: 'Carbs',
                  consumed: totals.carbsG,
                  goal: carbGoal,
                  color: context.colors.carbs,
                ),
                const SizedBox(height: 12),
                MacroProgressRow(
                  label: 'Fat',
                  consumed: totals.fatG,
                  goal: fatGoal,
                  color: context.colors.fat,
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
                Expanded(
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
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (int i = 0; i < 8; i++)
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i < waterDots
                                    ? context.colors.protein
                                    : context.colors.border,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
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
                  onPressed: () => store.addWater(250),
                  style: IconButton.styleFrom(
                    backgroundColor: context.colors.surfaceElevated,
                    foregroundColor: context.colors.textPrimary,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.add_rounded),
                ),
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
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                _isViewingToday
                    ? "Today's Meals"
                    : 'Meals · ${dateFmt.format(store.selectedDate)}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 8),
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
        Card(
          child: Column(
            children: [
              for (int i = 0; i < MealType.values.length; i++) ...[
                _MealGroupRow(
                  mealType: MealType.values[i],
                  entries: store.selectedDayMeals
                      .where((e) => e.mealType == MealType.values[i])
                      .toList(),
                  onAdd: () => widget.onOpenLog(MealType.values[i]),
                  onDelete: store.deleteMeal,
                ),
                if (i < MealType.values.length - 1) const Divider(),
              ],
            ],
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
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => store.selectDate(DateTime.now()),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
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
              border: Border.all(color: context.colors.warning.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                Icon(Icons.open_in_new_rounded, color: context.colors.warning, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Sign-in popups can be blocked inside embedded previews. Open the app URL directly in a browser tab to sign in with Google.',
                    style: TextStyle(fontSize: 12.5, color: context.colors.textPrimary),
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
          primary: primaryPane,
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
              color: isSynced ? context.colors.accentSoft : context.colors.surface,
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
                      : (isSyncing ? Icons.sync_rounded : Icons.cloud_off_outlined),
                  size: 16,
                  color: color,
                ),
                const SizedBox(width: 6),
                Text(
                  isSynced ? 'Synced' : (isSyncing ? 'Syncing' : 'Sign In'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isSynced ? context.colors.accent : context.colors.textPrimary,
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
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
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

class _MealGroupRow extends StatefulWidget {
  const _MealGroupRow({
    required this.mealType,
    required this.entries,
    required this.onAdd,
    required this.onDelete,
  });

  final MealType mealType;
  final List<MealEntry> entries;
  final VoidCallback onAdd;
  final ValueChanged<MealEntry> onDelete;

  @override
  State<_MealGroupRow> createState() => _MealGroupRowState();
}

class _MealGroupRowState extends State<_MealGroupRow> {
  bool _expanded = false;

  Color _dotColor(MealType t) {
    switch (t) {
      case MealType.breakfast:
        return context.colors.protein;
      case MealType.lunch:
        return context.colors.carbs;
      case MealType.dinner:
        return context.colors.accent;
      case MealType.snack:
        return context.colors.fat;
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalKcal = widget.entries.fold<double>(0, (s, e) => s + e.calories);
    final summary = widget.entries.isEmpty
        ? 'Tap + to add'
        : widget.entries.map((e) => e.foodName).take(2).join(', ');

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Column(
        children: [
          InkWell(
            onTap: widget.entries.isEmpty
                ? widget.onAdd
                : () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: _dotColor(widget.mealType),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.mealType.label,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${totalKcal.round()} kcal',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (widget.entries.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: AnimatedRotation(
                        turns: _expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 20,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Add to ${widget.mealType.label}',
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: widget.onAdd,
                    icon: Icon(
                      Icons.add_circle_outline_rounded,
                      size: 21,
                      color: context.colors.accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded && widget.entries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 0, 8, 12),
              child: Column(
                children: [
                  for (final entry in widget.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          if (entry.photoDataUrl.isNotEmpty) ...[
                            _MealThumbnail(dataUrl: entry.photoDataUrl),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.foodName,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${entry.calories.round()} kcal · '
                                  'P ${entry.proteinG.round()}g · '
                                  'C ${entry.carbsG.round()}g · '
                                  'F ${entry.fatG.round()}g',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: context.colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove meal',
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            onPressed: () => widget.onDelete(entry),
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: context.colors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MealThumbnail extends StatelessWidget {
  const _MealThumbnail({required this.dataUrl});
  final String dataUrl;

  @override
  Widget build(BuildContext context) {
    final comma = dataUrl.indexOf(',');
    if (comma == -1) return const SizedBox.shrink();
    try {
      final bytes = base64Decode(dataUrl.substring(comma + 1));
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.memory(bytes, width: 38, height: 38, fit: BoxFit.cover),
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
  }
}
