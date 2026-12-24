import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/nutrition_models.dart';
import '../services/nutrition_store.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/macro_charts.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key, required this.store});
  final NutritionStore store;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int _rangeDays = 7;
  bool _syncingHealth = false;

  Future<void> _syncHealthConnect() async {
    setState(() => _syncingHealth = true);
    final outcome = await widget.store.syncHealthConnect();
    if (!mounted) return;
    setState(() => _syncingHealth = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(outcome.message)),
    );
  }

  void _openLogBodyMetricSheet() {
    final latest = widget.store.latestBodyMetric;
    final weightCtrl = TextEditingController(
      text: (latest?.weightKg ?? 71.4).toStringAsFixed(1),
    );
    final bfCtrl = TextEditingController(
      text: (latest?.bodyFatPct ?? 16.5).toStringAsFixed(1),
    );
    final heightCtrl = TextEditingController(
      text: (latest?.heightCm ?? 174).toStringAsFixed(0),
    );
    final activeCtrl = TextEditingController(
      text: (latest?.activeCaloriesKcal ?? 460).round().toString(),
    );
    final stepsCtrl = TextEditingController(
      text: (latest?.steps ?? 9200).toString(),
    );

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.surface,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            20 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Log Body Composition & Activity',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Saves to your synced cloud profile and adapts daily & weekly macro targets when Health Connect auto-adapt is enabled.',
                  style: TextStyle(fontSize: 12.5, color: context.colors.textSecondary),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: weightCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Weight (kg)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: bfCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Body Fat (%)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: heightCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Height (cm)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: activeCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Active kcal'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: stepsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Daily Steps'),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      final w = double.tryParse(weightCtrl.text) ?? 70;
                      final bf = double.tryParse(bfCtrl.text) ?? 0;
                      final h = double.tryParse(heightCtrl.text) ?? 174;
                      final active = double.tryParse(activeCtrl.text) ?? 0;
                      final steps = int.tryParse(stepsCtrl.text) ?? 0;
                      final lean = bf > 0 ? w * (1 - bf / 100) : 0.0;
                      final bmi = h > 100 ? w / ((h / 100) * (h / 100)) : 0.0;
                      final bmr = lean > 20 ? 370 + (21.6 * lean) : 0.0;

                      Navigator.of(ctx).pop();
                      final ok = await widget.store.saveBodyMetric(
                        BodyMetric(
                          id: '',
                          ownerId: widget.store.user?.uid ?? '',
                          dateKey: widget.store.selectedDateKey,
                          weightKg: w,
                          bodyFatPct: bf,
                          leanBodyMassKg: lean,
                          bmi: bmi,
                          bmrKcal: bmr,
                          heightCm: h,
                          activeCaloriesKcal: active,
                          steps: steps,
                          source: 'manual',
                          recordedAt: DateTime.now().toUtc().toIso8601String(),
                        ),
                      );
                      if (!mounted) return;
                      if (ok) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Body composition saved & goals updated.'),
                          ),
                        );
                      }
                    },
                    child: const Text('Save & Adapt Targets'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = AdaptiveLayoutInfo.of(context);
    final store = widget.store;
    final profile = store.profile;
    final series = store.calorieSeries(_rangeDays);
    final weekly = store.currentWeekTotals;
    final fmt = NumberFormat('#,###');

    final loggedDays = series.where((p) => p.calories > 0).toList();
    final avgCalories = loggedDays.isEmpty
        ? 0.0
        : loggedDays.fold<double>(0, (s, p) => s + p.calories) / loggedDays.length;
    final pctVsGoal = profile.dailyCalorieGoal > 0
        ? (((avgCalories - profile.dailyCalorieGoal) / profile.dailyCalorieGoal) * 100)
            .round()
        : 0;
    final proteinHits = series
        .where((p) => p.proteinG >= profile.dailyProteinGoal * 0.9)
        .length;

    final metricsOrdered = store.bodyMetrics.reversed.toList();
    final weightPoints = metricsOrdered
        .map((m) => (label: m.dateKey.substring(5), value: m.weightKg))
        .toList();
    final latest = store.latestBodyMetric;

    final primaryPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Daily Calories Bar Chart Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.circle, size: 8, color: context.colors.accent),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Daily Calories',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              fmt.format(avgCalories.round()),
                              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'kcal avg',
                              style: TextStyle(color: context.colors.textSecondary, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'Goal: ${fmt.format(profile.dailyCalorieGoal)}',
                        style: TextStyle(
                          color: context.colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                CalorieBarChart(
                  points: series,
                  goalCalories: profile.dailyCalorieGoal,
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // 2-Column KPI Cards
        Row(
          children: [
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Daily Avg',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.colors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${fmt.format(avgCalories.round())} kcal',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: pctVsGoal > 0
                              ? context.colors.dangerSoft
                              : context.colors.accentSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${pctVsGoal >= 0 ? '+' : ''}$pctVsGoal% vs goal',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: pctVsGoal > 0
                                ? context.colors.danger
                                : context.colors.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Protein Hit',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.colors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '$proteinHits / $_rangeDays days',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            size: 14,
                            color: context.colors.accent,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              '${((proteinHits / _rangeDays) * 100).round()}% consistency',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: context.colors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Weekly Macro Budget Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Weekly Macro Targets',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 14),
                MacroProgressRow(
                  label: 'Weekly Calories',
                  consumed: weekly.calories,
                  goal: profile.weeklyCalorieGoal,
                  color: context.colors.accent,
                  unit: ' kcal',
                ),
                const SizedBox(height: 12),
                MacroProgressRow(
                  label: 'Weekly Protein',
                  consumed: weekly.proteinG,
                  goal: profile.weeklyProteinGoal,
                  color: context.colors.protein,
                ),
                const SizedBox(height: 12),
                MacroProgressRow(
                  label: 'Weekly Carbs',
                  consumed: weekly.carbsG,
                  goal: profile.weeklyCarbsGoal,
                  color: context.colors.carbs,
                ),
                const SizedBox(height: 12),
                MacroProgressRow(
                  label: 'Weekly Fat',
                  consumed: weekly.fatG,
                  goal: profile.weeklyFatGoal,
                  color: context.colors.fat,
                ),
              ],
            ),
          ),
        ),
      ],
    );

    final secondaryPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Google Health Connect: Body Composition & Weight Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.monitor_weight_outlined,
                      size: 18,
                      color: context.colors.protein,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Weight & Body Composition',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    TextButton(
                      onPressed: _openLogBodyMetricSheet,
                      child: const Text('+ Log'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    Text(
                      latest != null
                          ? '${latest.weightKg.toStringAsFixed(1)} kg'
                          : '— kg',
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: context.colors.protein.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Target: ${profile.targetWeightKg.toStringAsFixed(1)} kg · ${profile.fitnessGoalMode.label}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: context.colors.protein,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                WeightSparklineChart(weights: weightPoints),
                if (latest != null) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 16,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      _CompPill('Body Fat', '${latest.bodyFatPct.toStringAsFixed(1)}%'),
                      _CompPill('Lean Mass', '${latest.leanBodyMassKg.toStringAsFixed(1)} kg'),
                      _CompPill('BMI', latest.bmi > 0 ? latest.bmi.toStringAsFixed(1) : '—'),
                      _CompPill('BMR', latest.bmrKcal > 0 ? '${latest.bmrKcal.round()}' : '—'),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  store.isSignedIn
                      ? 'Synced to Google account: ${store.user?.email ?? 'Signed in'}'
                      : 'Sign in with Google to save Health Connect body composition to your account.',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _syncingHealth ? null : _syncHealthConnect,
                    icon: _syncingHealth
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.health_and_safety_outlined,
                            color: context.colors.accent,
                          ),
                    label: Text(
                      _syncingHealth
                          ? 'Syncing Google Health Connect...'
                          : 'Sync Google Health Connect',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Subtle Cloud Sync Status Bar
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Icon(
                  store.isSignedIn
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_off_outlined,
                  color: store.isSignedIn ? context.colors.accent : context.colors.textSecondary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    store.isSignedIn
                        ? 'Cloud Sync Active · Synced across your devices'
                        : 'Sign in with Google to enable live cross-device cloud sync',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );

    return ListView(
      padding: layout.pagePadding,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'THE WONG NUTRITION',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: context.colors.accent,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Insights',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            SegmentedButton<int>(
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
              ),
              segments: const [
                ButtonSegment(value: 7, label: Text('7D')),
                ButtonSegment(value: 30, label: Text('30D')),
              ],
              selected: {_rangeDays},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _rangeDays = s.first),
            ),
          ],
        ),
        const SizedBox(height: 16),
        AdaptiveTwoPane(
          info: layout,
          primary: primaryPane,
          secondary: secondaryPane,
          primaryFlex: 1,
          secondaryFlex: 1,
          verticalSpacing: 12,
        ),
      ],
    );
  }
}

class _CompPill extends StatelessWidget {
  const _CompPill(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: context.colors.textSecondary),
        ),
      ],
    );
  }
}
