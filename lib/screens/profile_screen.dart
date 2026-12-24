import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sg_food_id_catalog.dart';
import '../models/nutrition_models.dart';
import '../services/nutrition_store.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/google_health_backup_card.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.store});
  final NutritionStore store;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late TextEditingController _targetWeightCtrl;
  late TextEditingController _dailyCalCtrl;
  late TextEditingController _dailyProCtrl;
  late TextEditingController _dailyCarbCtrl;
  late TextEditingController _dailyFatCtrl;
  late TextEditingController _dailyWaterCtrl;
  late TextEditingController _dailyStepsCtrl;
  late TextEditingController _weeklyCalCtrl;
  late TextEditingController _weeklyProCtrl;
  late TextEditingController _weeklyCarbCtrl;
  late TextEditingController _weeklyFatCtrl;

  late FitnessGoalMode _goalMode;
  late bool _linkWeeklyToDaily;
  late bool _alertCalories;
  late bool _alertProtein;
  late bool _alertCarbs;
  late bool _alertFat;
  late bool _alertWeekly;
  late double _warningPct;
  late bool _reminderEnabled;
  late int _reminderHour;
  late bool _healthConnectAutoAdapt;

  String _hydratedStamp = '';
  bool _saving = false;
  bool _copyingAi = false;

  @override
  void initState() {
    super.initState();
    _initControllers(widget.store.profile);
  }

  void _initControllers(UserProfile p) {
    _hydratedStamp = p.updatedAt;
    _targetWeightCtrl = TextEditingController(text: p.targetWeightKg.toStringAsFixed(1));
    _dailyCalCtrl = TextEditingController(text: '${p.dailyCalorieGoal}');
    _dailyProCtrl = TextEditingController(text: '${p.dailyProteinGoal}');
    _dailyCarbCtrl = TextEditingController(text: '${p.dailyCarbsGoal}');
    _dailyFatCtrl = TextEditingController(text: '${p.dailyFatGoal}');
    _dailyWaterCtrl = TextEditingController(text: '${p.dailyWaterMlGoal}');
    _dailyStepsCtrl = TextEditingController(text: '${p.dailyStepsGoal}');
    _weeklyCalCtrl = TextEditingController(text: '${p.weeklyCalorieGoal}');
    _weeklyProCtrl = TextEditingController(text: '${p.weeklyProteinGoal}');
    _weeklyCarbCtrl = TextEditingController(text: '${p.weeklyCarbsGoal}');
    _weeklyFatCtrl = TextEditingController(text: '${p.weeklyFatGoal}');

    _goalMode = p.fitnessGoalMode;
    // Linked only when every weekly budget is seven times its daily goal, so
    // a single hand-set weekly value keeps the weekly fields open and saved.
    _linkWeeklyToDaily = p.weeklyCalorieGoal == p.dailyCalorieGoal * 7 &&
        p.weeklyProteinGoal == p.dailyProteinGoal * 7 &&
        p.weeklyCarbsGoal == p.dailyCarbsGoal * 7 &&
        p.weeklyFatGoal == p.dailyFatGoal * 7;
    _alertCalories = p.alertOnCaloriesExceeded;
    _alertProtein = p.alertOnProteinExceeded;
    _alertCarbs = p.alertOnCarbsExceeded;
    _alertFat = p.alertOnFatExceeded;
    _alertWeekly = p.alertOnWeeklyExceeded;
    _warningPct = p.warningThresholdPct.toDouble();
    _reminderEnabled = p.reminderEnabled;
    _reminderHour = p.reminderHour;
    _healthConnectAutoAdapt = p.healthConnectAutoAdapt;
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final p = widget.store.profile;
    if (p.updatedAt != _hydratedStamp && !_saving) {
      _syncControllerValues(p);
    }
  }

  void _syncControllerValues(UserProfile p) {
    _hydratedStamp = p.updatedAt;
    _targetWeightCtrl.text = p.targetWeightKg.toStringAsFixed(1);
    _dailyCalCtrl.text = '${p.dailyCalorieGoal}';
    _dailyProCtrl.text = '${p.dailyProteinGoal}';
    _dailyCarbCtrl.text = '${p.dailyCarbsGoal}';
    _dailyFatCtrl.text = '${p.dailyFatGoal}';
    _dailyWaterCtrl.text = '${p.dailyWaterMlGoal}';
    _dailyStepsCtrl.text = '${p.dailyStepsGoal}';
    _weeklyCalCtrl.text = '${p.weeklyCalorieGoal}';
    _weeklyProCtrl.text = '${p.weeklyProteinGoal}';
    _weeklyCarbCtrl.text = '${p.weeklyCarbsGoal}';
    _weeklyFatCtrl.text = '${p.weeklyFatGoal}';
    _goalMode = p.fitnessGoalMode;
    _alertCalories = p.alertOnCaloriesExceeded;
    _alertProtein = p.alertOnProteinExceeded;
    _alertCarbs = p.alertOnCarbsExceeded;
    _alertFat = p.alertOnFatExceeded;
    _alertWeekly = p.alertOnWeeklyExceeded;
    _warningPct = p.warningThresholdPct.toDouble();
    _reminderEnabled = p.reminderEnabled;
    _reminderHour = p.reminderHour;
    _healthConnectAutoAdapt = p.healthConnectAutoAdapt;
  }

  @override
  void dispose() {
    _targetWeightCtrl.dispose();
    _dailyCalCtrl.dispose();
    _dailyProCtrl.dispose();
    _dailyCarbCtrl.dispose();
    _dailyFatCtrl.dispose();
    _dailyWaterCtrl.dispose();
    _dailyStepsCtrl.dispose();
    _weeklyCalCtrl.dispose();
    _weeklyProCtrl.dispose();
    _weeklyCarbCtrl.dispose();
    _weeklyFatCtrl.dispose();
    super.dispose();
  }

  /// Reads a whole-number goal. Decimals are rounded and thousands separators
  /// ignored; text that is not a number keeps [current] rather than swapping
  /// in an unrelated default.
  static int _readGoal(TextEditingController ctrl, int current) {
    final typed = num.tryParse(ctrl.text.trim().replaceAll(',', ''));
    return typed == null || !typed.isFinite ? current : typed.round();
  }

  ({int calories, int protein, int carbs, int fat}) _readDailyGoals() {
    final p = widget.store.profile;
    return (
      calories: _readGoal(_dailyCalCtrl, p.dailyCalorieGoal),
      protein: _readGoal(_dailyProCtrl, p.dailyProteinGoal),
      carbs: _readGoal(_dailyCarbCtrl, p.dailyCarbsGoal),
      fat: _readGoal(_dailyFatCtrl, p.dailyFatGoal),
    );
  }

  void _syncWeeklyFieldsFromDaily() {
    final daily = _readDailyGoals();
    _weeklyCalCtrl.text = '${daily.calories * 7}';
    _weeklyProCtrl.text = '${daily.protein * 7}';
    _weeklyCarbCtrl.text = '${daily.carbs * 7}';
    _weeklyFatCtrl.text = '${daily.fat * 7}';
  }

  Future<void> _saveTargets() async {
    setState(() => _saving = true);
    if (_linkWeeklyToDaily) {
      _syncWeeklyFieldsFromDaily();
    }

    final current = widget.store.profile;
    final daily = _readDailyGoals();
    final typedWeight = double.tryParse(_targetWeightCtrl.text.trim());
    final updated = current.copyWith(
      fitnessGoalMode: _goalMode,
      targetWeightKg:
          typedWeight == null || !typedWeight.isFinite ? current.targetWeightKg : typedWeight,
      dailyCalorieGoal: daily.calories,
      dailyProteinGoal: daily.protein,
      dailyCarbsGoal: daily.carbs,
      dailyFatGoal: daily.fat,
      dailyWaterMlGoal: _readGoal(_dailyWaterCtrl, current.dailyWaterMlGoal),
      dailyStepsGoal: _readGoal(_dailyStepsCtrl, current.dailyStepsGoal),
      // When linked, the weekly fields were just set to seven times daily.
      weeklyCalorieGoal: _readGoal(_weeklyCalCtrl, daily.calories * 7),
      weeklyProteinGoal: _readGoal(_weeklyProCtrl, daily.protein * 7),
      weeklyCarbsGoal: _readGoal(_weeklyCarbCtrl, daily.carbs * 7),
      weeklyFatGoal: _readGoal(_weeklyFatCtrl, daily.fat * 7),
      alertOnCaloriesExceeded: _alertCalories,
      alertOnProteinExceeded: _alertProtein,
      alertOnCarbsExceeded: _alertCarbs,
      alertOnFatExceeded: _alertFat,
      alertOnWeeklyExceeded: _alertWeekly,
      warningThresholdPct: _warningPct.round(),
      reminderEnabled: _reminderEnabled,
      reminderHour: _reminderHour,
      healthConnectAutoAdapt: _healthConnectAutoAdapt,
    ).sanitized();

    final ok = await widget.store.saveProfile(updated);
    if (!mounted) return;
    setState(() {
      _saving = false;
      // Show what was actually saved (rounded, clamped or kept) in the fields.
      if (ok) _syncControllerValues(updated);
    });
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Daily & weekly targets saved and synced.')),
      );
    }
  }

  Future<void> _handleCopyAiConfig() async {
    final store = widget.store;
    final user = store.user;
    if (!store.isSignedIn || user == null) {
      await store.signInWithGoogle();
      return;
    }

    setState(() => _copyingAi = true);
    try {
      final token = await user.getIdToken(true);
      if (!mounted) return;
      if (token == null || token.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not obtain a verified session token.')),
        );
        return;
      }
      final baseUrl = kIsWeb && Uri.base.hasAuthority
          ? Uri.base.origin
          : '<YOUR_HOSTED_APP_URL>';
      final snippet = const JsonEncoder.withIndent('  ').convert({
        'mcpServers': {
          'the-wong-nutrition': {
            'type': 'http',
            'url': '$baseUrl/api/ai/mcp',
            'headers': {
              'Authorization': 'Bearer $token',
            },
          },
        },
      });
      await Clipboard.setData(ClipboardData(text: snippet));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Copied Claude / MCP config with short-lived (~1h) verified token.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not generate AI connection token right now.')),
      );
    } finally {
      if (mounted) setState(() => _copyingAi = false);
    }
  }

  Future<void> _openGeminiKeySheet() async {
    final saved = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: context.colors.surface,
      builder: (_) => _GeminiKeySheet(
        initialKey: widget.store.photoAnalyzer.userGeminiApiKey,
        onTestKey: widget.store.photoAnalyzer.testGeminiApiKey,
      ),
    );
    if (!mounted || saved == null) return;
    final accepted = await widget.store.photoAnalyzer.saveUserGeminiApiKey(saved);
    if (!mounted) return;
    if (!accepted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid API key format (must not contain spaces or control characters).'),
        ),
      );
      return;
    }
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          widget.store.photoAnalyzer.hasUserGeminiKey
              ? 'Gemini Vision key saved securely on this device (never uploaded to cloud).'
              : 'Cleared saved Gemini Vision key. Using Smart Visual SG FoodID.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = AdaptiveLayoutInfo.of(context);
    final store = widget.store;
    final user = store.user;
    final mcpDisplayUrl = kIsWeb && Uri.base.hasAuthority
        ? '${Uri.base.origin}/api/ai/mcp'
        : '/api/ai/mcp';

    final primaryPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Account & Cloud Sync Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: context.colors.accentSoft,
                  child: Icon(
                    store.isSignedIn ? Icons.person_rounded : Icons.cloud_outlined,
                    color: context.colors.accent,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        store.isSignedIn
                            ? (user?.displayName?.isNotEmpty == true
                                ? user!.displayName!
                                : 'Signed In')
                            : 'Cloud Sync Off',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        store.isSignedIn
                            ? (user?.email ?? 'Synced across devices')
                            : 'Sign in with Google to sync meals, goals & Health Connect data',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (store.isSignedIn)
                  OutlinedButton(
                    onPressed: store.signOut,
                    child: const Text('Sign Out'),
                  )
                else
                  FilledButton(
                    onPressed: store.signInWithGoogle,
                    child: const Text('Sign In'),
                  ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        GoogleHealthBackupCard(store: store),

        const SizedBox(height: 14),

        // Fitness Goal Mode & Health Connect Auto-Adapt
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Fitness Goal & Health Connect',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in FitnessGoalMode.values)
                      ChoiceChip(
                        label: Text(mode.label),
                        selected: _goalMode == mode,
                        selectedColor: context.colors.accentSoft,
                        side: BorderSide(
                          color: _goalMode == mode
                              ? context.colors.accent
                              : context.colors.border,
                        ),
                        onSelected: (_) => setState(() => _goalMode = mode),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _targetWeightCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Target Weight (kg)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _dailyStepsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Daily Steps Goal'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Auto-adapt targets from Health Connect',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'Adjusts daily & weekly calories/macros using synced body composition, BMR & active calories.',
                    style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
                  ),
                  value: _healthConnectAutoAdapt,
                  onChanged: (v) => setState(() => _healthConnectAutoAdapt = v),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        // Daily & Weekly Macro Targets Card (2x2 clean mobile grids)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Daily & Weekly Target Macros',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Text(
                  'Daily Targets',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: context.colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _dailyCalCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          if (_linkWeeklyToDaily) _syncWeeklyFieldsFromDaily();
                        },
                        decoration: const InputDecoration(labelText: 'Calories (kcal)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _dailyWaterCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Water (ml)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _dailyProCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          if (_linkWeeklyToDaily) _syncWeeklyFieldsFromDaily();
                        },
                        decoration: const InputDecoration(labelText: 'Protein (g)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _dailyCarbCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          if (_linkWeeklyToDaily) _syncWeeklyFieldsFromDaily();
                        },
                        decoration: const InputDecoration(labelText: 'Carbs (g)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _dailyFatCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) {
                    if (_linkWeeklyToDaily) _syncWeeklyFieldsFromDaily();
                  },
                  decoration: const InputDecoration(labelText: 'Fat (g)'),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Auto-link Weekly = 7 × Daily',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'Turn off to set a custom weekly macro budget (e.g., higher weekend allowance).',
                    style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
                  ),
                  value: _linkWeeklyToDaily,
                  onChanged: (v) {
                    setState(() {
                      _linkWeeklyToDaily = v;
                      if (v) _syncWeeklyFieldsFromDaily();
                    });
                  },
                ),
                if (!_linkWeeklyToDaily) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Custom Weekly Budget',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: context.colors.accent,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _weeklyCalCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Weekly Calories'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _weeklyProCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Weekly Protein (g)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _weeklyCarbCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Weekly Carbs (g)'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _weeklyFatCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Weekly Fat (g)'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );

    final secondaryPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Notifications & Exceeded Reminders Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Notifications & Exceeded Alerts',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Get instant alerts when daily or weekly calorie and macro limits are approached or exceeded.',
                  style: TextStyle(fontSize: 12.5, color: context.colors.textSecondary),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Alert when Calories exceeded'),
                  value: _alertCalories,
                  onChanged: (v) => setState(() => _alertCalories = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Alert when Protein exceeded'),
                  value: _alertProtein,
                  onChanged: (v) => setState(() => _alertProtein = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Alert when Carbs exceeded'),
                  value: _alertCarbs,
                  onChanged: (v) => setState(() => _alertCarbs = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Alert when Fat exceeded'),
                  value: _alertFat,
                  onChanged: (v) => setState(() => _alertFat = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Monitor Weekly Macro Budgets'),
                  value: _alertWeekly,
                  onChanged: (v) => setState(() => _alertWeekly = v),
                ),
                const Divider(),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Early Warning Threshold',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_warningPct.round()}%',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: context.colors.accent,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _warningPct,
                  min: 70,
                  max: 100,
                  divisions: 6,
                  activeColor: context.colors.accent,
                  label: '${_warningPct.round()}%',
                  onChanged: (v) => setState(() => _warningPct = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Daily Check-In Reminder (${_reminderHour.clamp(6, 22).toString().padLeft(2, '0')}:00)',
                  ),
                  value: _reminderEnabled,
                  onChanged: (v) => setState(() => _reminderEnabled = v),
                ),
                if (_reminderEnabled)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      Text(
                        'Reminder Hour:',
                        style: TextStyle(fontSize: 12.5, color: context.colors.textSecondary),
                      ),
                      DropdownButton<int>(
                        value: _reminderHour.clamp(6, 22),
                        dropdownColor: context.colors.surfaceElevated,
                        items: [
                          for (int h = 6; h <= 22; h++)
                            DropdownMenuItem(
                              value: h,
                              child: Text('${h.toString().padLeft(2, '0')}:00'),
                            ),
                        ],
                        onChanged: (h) {
                          if (h != null) setState(() => _reminderHour = h);
                        },
                      ),
                      TextButton(
                        onPressed: () async {
                          await store.notifications.sendTestReminder(
                            reminderHour: _reminderHour.clamp(6, 22),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Test reminder notification dispatched.'),
                            ),
                          );
                        },
                        child: const Text('Test Alert'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // AI Connection (Claude / MCP) Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.hub_outlined, size: 18, color: context.colors.accent),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'AI Connection (Claude & MCP)',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Connect your synced nutrition logs, daily/weekly macro budgets, and Health Connect body composition to Claude or any MCP-compatible AI tool via verified bearer auth.',
                  style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: context.colors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.colors.border),
                  ),
                  child: Text(
                    'MCP Endpoint: POST $mcpDisplayUrl\n'
                    'Tools: get_nutrition_summary · list_meal_entries · get_body_composition · get_macro_targets',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _copyingAi ? null : _handleCopyAiConfig,
                    icon: _copyingAi
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.copy_rounded, size: 16, color: context.colors.accent),
                    label: Text(
                      store.isSignedIn
                          ? 'Copy Claude / MCP Config (Short-Lived Token)'
                          : 'Sign In to Generate AI Connection Token',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Divider(),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 16, color: context.colors.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        store.photoAnalyzer.hasUserGeminiKey
                            ? 'AI Meal Photo Vision: Gemini Key Saved on Device'
                            : 'AI Meal Photo Vision: Smart Visual (Add Gemini Key)',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton(
                      onPressed: _openGeminiKeySheet,
                      child: Text(store.photoAnalyzer.hasUserGeminiKey ? 'Update' : 'Configure'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        // Official HPB SG FoodID & Open Food Facts Attribution Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Nutrition Data Sources',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  SgFoodIdCatalog.attribution,
                  style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Packaged food & barcode nutrition lookups use Open Food Facts (ODbL). '
                  'Android body composition & weight sync uses Google Health Connect with read-only user consent. '
                  'Meals and water are written to Health Connect only when you turn that on.',
                  style: TextStyle(fontSize: 12, color: context.colors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ],
    );

    final saveGoalsButton = FilledButton.icon(
      onPressed: _saving ? null : _saveTargets,
      icon: const Icon(Icons.save_outlined),
      label: Text(_saving ? 'Saving...' : 'Save Daily & Weekly Goals'),
    );

    return ListView(
      padding: layout.pagePadding,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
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
                  'Profile & Goals',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            if (layout.useTwoPane) saveGoalsButton,
          ],
        ),
        const SizedBox(height: 16),
        AdaptiveTwoPane(
          info: layout,
          primary: primaryPane,
          secondary: secondaryPane,
          primaryFlex: 1,
          secondaryFlex: 1,
          verticalSpacing: 14,
        ),
        const SizedBox(height: 16),
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: layout.useTwoPane ? 480 : (layout.useNavigationRail ? 640 : double.infinity),
            ),
            child: SizedBox(
              width: double.infinity,
              child: saveGoalsButton,
            ),
          ),
        ),
      ],
    );
  }
}

class _GeminiKeySheet extends StatefulWidget {
  const _GeminiKeySheet({
    required this.initialKey,
    required this.onTestKey,
  });
  final String initialKey;
  final Future<({bool ok, String message})> Function(String key) onTestKey;

  @override
  State<_GeminiKeySheet> createState() => _GeminiKeySheetState();
}

class _GeminiKeySheetState extends State<_GeminiKeySheet> {
  late final TextEditingController _ctrl;
  bool _obscure = true;
  bool _testing = false;
  ({bool ok, String message})? _testResult;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialKey);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _runKeyTest() async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final res = await widget.onTestKey(_ctrl.text.trim());
      if (!mounted) return;
      setState(() => _testResult = res);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _testResult = (ok: false, message: 'Could not test Gemini key right now.');
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'AI Meal Photo Vision (Gemini)',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Optional: paste a Google AI Studio Gemini API key to enable full multimodal plate & ingredient identification. Saved securely on this device only (never uploaded to cloud; cleared on Sign Out).',
              style: TextStyle(fontSize: 12.5, color: context.colors.textSecondary),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _ctrl,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) {
                if (_testResult != null) setState(() => _testResult = null);
              },
              decoration: InputDecoration(
                labelText: 'Gemini API Key (optional)',
                hintText: 'AIza...',
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Show key' : 'Hide key',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            if (_testResult != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _testResult!.ok
                      ? context.colors.accentSoft
                      : context.colors.dangerContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      _testResult!.ok
                          ? Icons.check_circle_rounded
                          : Icons.error_outline_rounded,
                      size: 16,
                      color: _testResult!.ok
                          ? context.colors.accent
                          : context.colors.onDangerContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _testResult!.message,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _testResult!.ok
                              ? context.colors.accent
                              : context.colors.onDangerContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _testing ? null : _runKeyTest,
                icon: _testing
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.bolt_rounded, size: 17, color: context.colors.accent),
                label: Text(_testing ? 'Testing Gemini Connection...' : 'Test Gemini Key'),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (widget.initialKey.isNotEmpty) ...[
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      ),
                      onPressed: () => Navigator.of(context).pop(''),
                      child: const Text('Clear Key'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                    ),
                    onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
                    child: const Text('Save Key'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
