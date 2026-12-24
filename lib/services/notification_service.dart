import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/nutrition_models.dart';

/// Pure evaluator checking daily & weekly calorie/macro limits against [UserProfile]
/// targets and generating owner-scoped, deduplicated warning/exceeded alerts.
class MacroAlertEvaluator {
  MacroAlertEvaluator._();

  static String _weekStartKey(String dateKey) {
    final safe = InputSanitizer.sanitizeDateKey(dateKey);
    final parts = safe.split('-');
    final dt = DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
    final weekStart = DateTime(dt.year, dt.month, dt.day - (dt.weekday - 1));
    return InputSanitizer.formatDateKey(weekStart);
  }

  static List<MacroAlert> evaluate({
    required String ownerId,
    required String dateKey,
    required UserProfile profile,
    required MacroTotals dailyTotals,
    required MacroTotals weeklyTotals,
    required List<MacroAlert> existingAlerts,
  }) {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final safeOwner = InputSanitizer.cleanText(ownerId, maxLength: 128, fallback: 'local');
    final safeDateKey = InputSanitizer.sanitizeDateKey(dateKey);
    final weekKey = _weekStartKey(safeDateKey);
    final alerts = <MacroAlert>[];
    final warnRatio = profile.warningThresholdPct / 100.0;

    String buildAlertId(String scope, String nutrient, String severity) {
      final periodKey = scope == 'weekly' ? weekKey : safeDateKey;
      return '${safeOwner}_alert_${scope}_${nutrient}_${severity}_$periodKey';
    }

    bool alreadyExists(String scope, String nutrient, String severity) {
      final expectedId = buildAlertId(scope, nutrient, severity);
      return existingAlerts.any((a) => a.id == expectedId);
    }

    void check({
      required String scope,
      required String nutrient,
      required String label,
      required String unit,
      required double current,
      required int target,
      required bool enabled,
    }) {
      // A total that is not a finite number cannot be rounded or compared.
      if (!enabled || target <= 0 || !current.isFinite) return;
      final ratio = current / target;

      if (ratio > 1.0) {
        if (!alreadyExists(scope, nutrient, 'exceeded')) {
          final overBy = (current - target).round();
          alerts.add(
            MacroAlert(
              id: buildAlertId(scope, nutrient, 'exceeded'),
              ownerId: ownerId,
              dateKey: safeDateKey,
              scope: scope,
              nutrient: nutrient,
              severity: 'exceeded',
              message:
                  '${scope == 'weekly' ? 'Weekly' : 'Daily'} $label target exceeded by $overBy $unit '
                  '(${current.round()} / $target $unit).',
              currentValue: current,
              targetValue: target.toDouble(),
              createdAt: nowIso,
            ),
          );
        }
      } else if (ratio >= warnRatio && warnRatio < 1.0) {
        if (!alreadyExists(scope, nutrient, 'warning') &&
            !alreadyExists(scope, nutrient, 'exceeded')) {
          final pct = (ratio * 100).round();
          alerts.add(
            MacroAlert(
              id: buildAlertId(scope, nutrient, 'warning'),
              ownerId: ownerId,
              dateKey: safeDateKey,
              scope: scope,
              nutrient: nutrient,
              severity: 'warning',
              message:
                  'Approaching ${scope == 'weekly' ? 'weekly' : 'daily'} $label limit: '
                  '$pct% (${current.round()} / $target $unit).',
              currentValue: current,
              targetValue: target.toDouble(),
              createdAt: nowIso,
            ),
          );
        }
      }
    }

    // Daily checks
    check(
      scope: 'daily',
      nutrient: 'calories',
      label: 'Calories',
      unit: 'kcal',
      current: dailyTotals.calories,
      target: profile.dailyCalorieGoal,
      enabled: profile.alertOnCaloriesExceeded,
    );
    check(
      scope: 'daily',
      nutrient: 'protein',
      label: 'Protein',
      unit: 'g',
      current: dailyTotals.proteinG,
      target: profile.dailyProteinGoal,
      enabled: profile.alertOnProteinExceeded,
    );
    check(
      scope: 'daily',
      nutrient: 'carbs',
      label: 'Carbs',
      unit: 'g',
      current: dailyTotals.carbsG,
      target: profile.dailyCarbsGoal,
      enabled: profile.alertOnCarbsExceeded,
    );
    check(
      scope: 'daily',
      nutrient: 'fat',
      label: 'Fat',
      unit: 'g',
      current: dailyTotals.fatG,
      target: profile.dailyFatGoal,
      enabled: profile.alertOnFatExceeded,
    );

    // Weekly checks (deduplicated per Monday-Sunday week)
    if (profile.alertOnWeeklyExceeded) {
      check(
        scope: 'weekly',
        nutrient: 'calories',
        label: 'Calories',
        unit: 'kcal',
        current: weeklyTotals.calories,
        target: profile.weeklyCalorieGoal,
        enabled: profile.alertOnCaloriesExceeded,
      );
      check(
        scope: 'weekly',
        nutrient: 'protein',
        label: 'Protein',
        unit: 'g',
        current: weeklyTotals.proteinG,
        target: profile.weeklyProteinGoal,
        enabled: profile.alertOnProteinExceeded,
      );
      check(
        scope: 'weekly',
        nutrient: 'carbs',
        label: 'Carbs',
        unit: 'g',
        current: weeklyTotals.carbsG,
        target: profile.weeklyCarbsGoal,
        enabled: profile.alertOnCarbsExceeded,
      );
      check(
        scope: 'weekly',
        nutrient: 'fat',
        label: 'Fat',
        unit: 'g',
        current: weeklyTotals.fatG,
        target: profile.weeklyFatGoal,
        enabled: profile.alertOnFatExceeded,
      );
    }

    return alerts;
  }
}

class NotificationService {
  NotificationService();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    try {
      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const settings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(settings: settings);

      if (defaultTargetPlatform == TargetPlatform.android) {
        await _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
      _initialized = true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('NotificationService init skipped: $e');
      }
    }
  }

  Future<void> showMacroAlert(MacroAlert alert) async {
    if (kIsWeb) return;
    await initialize();
    final title = alert.severity == 'exceeded'
        ? 'Macro Limit Exceeded'
        : (alert.severity == 'reminder'
            ? 'Nutrition Check-In Reminder'
            : 'Approaching Macro Target');

    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'macro_alerts',
          'Macro Target Alerts',
          channelDescription:
              'Notifications when daily or weekly calorie and macro targets are approached or exceeded.',
          importance: Importance.high,
          priority: Priority.high,
        ),
      );
      await _plugin.show(
        id: alert.id.hashCode & 0x7fffffff,
        title: title,
        body: alert.message,
        notificationDetails: details,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Local notification dispatch skipped: $e');
      }
    }
  }

  Future<void> sendTestReminder({required int reminderHour}) async {
    final alert = MacroAlert(
      id: 'local_alert_reminder_${DateTime.now().millisecondsSinceEpoch}',
      ownerId: '',
      dateKey: InputSanitizer.formatDateKey(DateTime.now()),
      scope: 'reminder',
      nutrient: 'calories',
      severity: 'reminder',
      message:
          'Daily check-in active for ${reminderHour.toString().padLeft(2, '0')}:00. '
          'Log your meals to keep daily & weekly macros on track.',
      currentValue: 0,
      targetValue: 0,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
    await showMacroAlert(alert);
  }
}
