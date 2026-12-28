import 'dart:math' as math;

enum MealType {
  breakfast('breakfast', 'Breakfast'),
  lunch('lunch', 'Lunch'),
  dinner('dinner', 'Dinner'),
  snack('snack', 'Snacks');

  const MealType(this.id, this.label);
  final String id;
  final String label;

  static MealType fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return MealType.lunch;
  }
}

enum FitnessGoalMode {
  cut('cut', 'Fat Loss (Cut)', -350, 2.2),
  maintain('maintain', 'Maintain', 0, 1.8),
  recomp('recomp', 'Body Recomp', -150, 2.3),
  leanBulk('lean_bulk', 'Lean Bulk', 250, 2.0);

  const FitnessGoalMode(
    this.id,
    this.label,
    this.calorieDelta,
    this.proteinPerKg,
  );
  final String id;
  final String label;
  final int calorieDelta;
  final double proteinPerKg;

  static FitnessGoalMode fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return FitnessGoalMode.maintain;
  }
}

enum FoodSource {
  sgFoodId('sg_food_id', 'HPB SG FoodID'),
  openFoodFacts('open_food_facts', 'Open Food Facts'),
  custom('custom', 'My Saved'),
  photo('photo', 'Meal Photo'),
  barcode('barcode', 'Barcode Scan');

  const FoodSource(this.id, this.label);
  final String id;
  final String label;

  static FoodSource fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return FoodSource.custom;
  }
}

/// Centralized input sanitization & validation matching firestore.rules bounds.
class InputSanitizer {
  InputSanitizer._();

  static final RegExp _controlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
  static final RegExp _datePattern = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
  static final RegExp _barcodePattern = RegExp(r'^[0-9A-Za-z\-]{4,64}$');
  static final RegExp _safePhotoDataUrl = RegExp(
    r'^data:image\/(jpeg|jpg|png|webp);base64,[A-Za-z0-9+/=]+$',
  );

  static String cleanText(String? input, {int maxLength = 160, String fallback = ''}) {
    if (input == null) return fallback;
    final stripped = input.replaceAll(_controlChars, '').trim();
    if (stripped.isEmpty) return fallback;
    if (stripped.length <= maxLength) return stripped;
    return _truncate(stripped, maxLength);
  }

  /// Cuts [text] to at most [maxLength] UTF-16 code units. A cut that would
  /// fall between the two halves of a surrogate pair (an emoji) drops the
  /// whole character, so the result is always valid text.
  static String _truncate(String text, int maxLength) {
    if (maxLength <= 0) return '';
    final lastKept = text.codeUnitAt(maxLength - 1);
    final splitsSurrogatePair = lastKept >= 0xD800 && lastKept <= 0xDBFF;
    return text.substring(0, splitsSurrogatePair ? maxLength - 1 : maxLength);
  }

  static String sanitizeBarcode(String? raw) {
    if (raw == null) return '';
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty || !_barcodePattern.hasMatch(cleaned)) return '';
    return cleaned;
  }

  static String sanitizeDateKey(String? raw, {DateTime? fallbackDate}) {
    if (raw != null) {
      final trimmed = raw.trim();
      if (_datePattern.hasMatch(trimmed)) {
        final parts = trimmed.split('-');
        final y = int.tryParse(parts[0]) ?? 0;
        final m = int.tryParse(parts[1]) ?? 0;
        final d = int.tryParse(parts[2]) ?? 0;
        final parsed = DateTime(y, m, d);
        if (parsed.year == y && parsed.month == m && parsed.day == d) {
          return trimmed;
        }
      }
    }
    final fallback = fallbackDate ?? DateTime.now();
    return formatDateKey(fallback);
  }

  static String sanitizeIsoTime(String? raw) {
    final cleaned = cleanText(raw, maxLength: 64);
    if (cleaned.length >= 19 &&
        RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}.*$')
            .hasMatch(cleaned)) {
      return cleaned;
    }
    return DateTime.now().toUtc().toIso8601String();
  }

  static String? safeString(Object? v) => v is String ? v : null;
  static num? safeNum(Object? v) => v is num ? v : (v is String ? num.tryParse(v) : null);
  static bool safeBool(Object? v, {bool fallback = false}) => v is bool ? v : fallback;

  static String sanitizePhotoDataUrl(String? raw, {int maxChars = 110000}) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.length > maxChars) return '';
    if (!_safePhotoDataUrl.hasMatch(raw)) return '';
    return raw;
  }

  static double clampDouble(num? value, double min, double max, {double fallback = 0}) {
    if (value == null || value.isNaN || value.isInfinite) return fallback;
    return math.min(max, math.max(min, value.toDouble()));
  }

  static int clampInt(num? value, int min, int max, {int fallback = 0}) {
    if (value == null || value.isNaN || value.isInfinite) return fallback;
    return math.min(max, math.max(min, value.round()));
  }

  static String formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}

class UserProfile {
  const UserProfile({
    required this.ownerId,
    required this.displayName,
    required this.email,
    required this.fitnessGoalMode,
    required this.targetWeightKg,
    required this.dailyCalorieGoal,
    required this.dailyProteinGoal,
    required this.dailyCarbsGoal,
    required this.dailyFatGoal,
    required this.dailyWaterMlGoal,
    required this.dailyStepsGoal,
    required this.weeklyCalorieGoal,
    required this.weeklyProteinGoal,
    required this.weeklyCarbsGoal,
    required this.weeklyFatGoal,
    required this.alertOnCaloriesExceeded,
    required this.alertOnProteinExceeded,
    required this.alertOnCarbsExceeded,
    required this.alertOnFatExceeded,
    required this.alertOnWeeklyExceeded,
    required this.warningThresholdPct,
    required this.reminderEnabled,
    required this.reminderHour,
    required this.healthConnectAutoAdapt,
    required this.updatedAt,
  });

  factory UserProfile.defaults({
    String ownerId = '',
    String displayName = '',
    String email = '',
  }) {
    return UserProfile(
      ownerId: ownerId,
      displayName: displayName,
      email: email,
      fitnessGoalMode: FitnessGoalMode.recomp,
      targetWeightKg: 70.0,
      dailyCalorieGoal: 2200,
      dailyProteinGoal: 165,
      dailyCarbsGoal: 220,
      dailyFatGoal: 70,
      dailyWaterMlGoal: 2500,
      dailyStepsGoal: 10000,
      weeklyCalorieGoal: 15400,
      weeklyProteinGoal: 1155,
      weeklyCarbsGoal: 1540,
      weeklyFatGoal: 490,
      alertOnCaloriesExceeded: true,
      alertOnProteinExceeded: false,
      alertOnCarbsExceeded: true,
      alertOnFatExceeded: true,
      alertOnWeeklyExceeded: true,
      warningThresholdPct: 90,
      reminderEnabled: true,
      reminderHour: 20,
      healthConnectAutoAdapt: true,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
  }

  final String ownerId;
  final String displayName;
  final String email;
  final FitnessGoalMode fitnessGoalMode;
  final double targetWeightKg;
  final int dailyCalorieGoal;
  final int dailyProteinGoal;
  final int dailyCarbsGoal;
  final int dailyFatGoal;
  final int dailyWaterMlGoal;
  final int dailyStepsGoal;
  final int weeklyCalorieGoal;
  final int weeklyProteinGoal;
  final int weeklyCarbsGoal;
  final int weeklyFatGoal;
  final bool alertOnCaloriesExceeded;
  final bool alertOnProteinExceeded;
  final bool alertOnCarbsExceeded;
  final bool alertOnFatExceeded;
  final bool alertOnWeeklyExceeded;
  final int warningThresholdPct;
  final bool reminderEnabled;
  final int reminderHour;
  final bool healthConnectAutoAdapt;
  final String updatedAt;

  UserProfile copyWith({
    String? ownerId,
    String? displayName,
    String? email,
    FitnessGoalMode? fitnessGoalMode,
    double? targetWeightKg,
    int? dailyCalorieGoal,
    int? dailyProteinGoal,
    int? dailyCarbsGoal,
    int? dailyFatGoal,
    int? dailyWaterMlGoal,
    int? dailyStepsGoal,
    int? weeklyCalorieGoal,
    int? weeklyProteinGoal,
    int? weeklyCarbsGoal,
    int? weeklyFatGoal,
    bool? alertOnCaloriesExceeded,
    bool? alertOnProteinExceeded,
    bool? alertOnCarbsExceeded,
    bool? alertOnFatExceeded,
    bool? alertOnWeeklyExceeded,
    int? warningThresholdPct,
    bool? reminderEnabled,
    int? reminderHour,
    bool? healthConnectAutoAdapt,
    String? updatedAt,
  }) {
    return UserProfile(
      ownerId: ownerId ?? this.ownerId,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      fitnessGoalMode: fitnessGoalMode ?? this.fitnessGoalMode,
      targetWeightKg: targetWeightKg ?? this.targetWeightKg,
      dailyCalorieGoal: dailyCalorieGoal ?? this.dailyCalorieGoal,
      dailyProteinGoal: dailyProteinGoal ?? this.dailyProteinGoal,
      dailyCarbsGoal: dailyCarbsGoal ?? this.dailyCarbsGoal,
      dailyFatGoal: dailyFatGoal ?? this.dailyFatGoal,
      dailyWaterMlGoal: dailyWaterMlGoal ?? this.dailyWaterMlGoal,
      dailyStepsGoal: dailyStepsGoal ?? this.dailyStepsGoal,
      weeklyCalorieGoal: weeklyCalorieGoal ?? this.weeklyCalorieGoal,
      weeklyProteinGoal: weeklyProteinGoal ?? this.weeklyProteinGoal,
      weeklyCarbsGoal: weeklyCarbsGoal ?? this.weeklyCarbsGoal,
      weeklyFatGoal: weeklyFatGoal ?? this.weeklyFatGoal,
      alertOnCaloriesExceeded:
          alertOnCaloriesExceeded ?? this.alertOnCaloriesExceeded,
      alertOnProteinExceeded:
          alertOnProteinExceeded ?? this.alertOnProteinExceeded,
      alertOnCarbsExceeded: alertOnCarbsExceeded ?? this.alertOnCarbsExceeded,
      alertOnFatExceeded: alertOnFatExceeded ?? this.alertOnFatExceeded,
      alertOnWeeklyExceeded:
          alertOnWeeklyExceeded ?? this.alertOnWeeklyExceeded,
      warningThresholdPct: warningThresholdPct ?? this.warningThresholdPct,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderHour: reminderHour ?? this.reminderHour,
      healthConnectAutoAdapt:
          healthConnectAutoAdapt ?? this.healthConnectAutoAdapt,
      updatedAt: updatedAt ?? DateTime.now().toUtc().toIso8601String(),
    );
  }

  Map<String, dynamic> toMap() => {
        'ownerId': InputSanitizer.cleanText(ownerId, maxLength: 128),
        'displayName': InputSanitizer.cleanText(displayName, maxLength: 120),
        'email': InputSanitizer.cleanText(email, maxLength: 200),
        'fitnessGoalMode': fitnessGoalMode.id,
        'targetWeightKg': InputSanitizer.clampDouble(targetWeightKg, 25, 300, fallback: 70),
        'dailyCalorieGoal': InputSanitizer.clampInt(dailyCalorieGoal, 800, 10000, fallback: 2200),
        'dailyProteinGoal': InputSanitizer.clampInt(dailyProteinGoal, 20, 600, fallback: 165),
        'dailyCarbsGoal': InputSanitizer.clampInt(dailyCarbsGoal, 0, 1200, fallback: 220),
        'dailyFatGoal': InputSanitizer.clampInt(dailyFatGoal, 10, 400, fallback: 70),
        'dailyWaterMlGoal': InputSanitizer.clampInt(dailyWaterMlGoal, 500, 10000, fallback: 2500),
        'dailyStepsGoal': InputSanitizer.clampInt(dailyStepsGoal, 1000, 100000, fallback: 10000),
        'weeklyCalorieGoal': InputSanitizer.clampInt(weeklyCalorieGoal, 5600, 70000, fallback: 15400),
        'weeklyProteinGoal': InputSanitizer.clampInt(weeklyProteinGoal, 140, 4200, fallback: 1155),
        'weeklyCarbsGoal': InputSanitizer.clampInt(weeklyCarbsGoal, 0, 8400, fallback: 1540),
        'weeklyFatGoal': InputSanitizer.clampInt(weeklyFatGoal, 70, 2800, fallback: 490),
        'alertOnCaloriesExceeded': alertOnCaloriesExceeded,
        'alertOnProteinExceeded': alertOnProteinExceeded,
        'alertOnCarbsExceeded': alertOnCarbsExceeded,
        'alertOnFatExceeded': alertOnFatExceeded,
        'alertOnWeeklyExceeded': alertOnWeeklyExceeded,
        'warningThresholdPct': InputSanitizer.clampInt(warningThresholdPct, 70, 100, fallback: 90),
        'reminderEnabled': reminderEnabled,
        'reminderHour': InputSanitizer.clampInt(reminderHour, 0, 23, fallback: 20),
        'healthConnectAutoAdapt': healthConnectAutoAdapt,
        'updatedAt': InputSanitizer.cleanText(updatedAt, maxLength: 64),
      };

  /// Whether every goal and setting is as [UserProfile.defaults] gives it:
  /// nothing in it was chosen by the person.
  bool get isDefault {
    const identity = {'ownerId', 'displayName', 'email', 'updatedAt'};
    final defaults = UserProfile.defaults().toMap();
    return toMap().entries.every(
      (field) => identity.contains(field.key) || field.value == defaults[field.key],
    );
  }

  /// This profile with the documented bounds applied, exactly as a copy
  /// read back from the cloud would be.
  UserProfile sanitized() => UserProfile.fromMap(toMap());

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      ownerId: InputSanitizer.cleanText(map['ownerId'] as String?, maxLength: 128),
      displayName: InputSanitizer.cleanText(map['displayName'] as String?, maxLength: 120),
      email: InputSanitizer.cleanText(map['email'] as String?, maxLength: 200),
      fitnessGoalMode: FitnessGoalMode.fromId(map['fitnessGoalMode'] as String?),
      targetWeightKg: InputSanitizer.clampDouble(map['targetWeightKg'] as num?, 25, 300, fallback: 70),
      dailyCalorieGoal: InputSanitizer.clampInt(map['dailyCalorieGoal'] as num?, 800, 10000, fallback: 2200),
      dailyProteinGoal: InputSanitizer.clampInt(map['dailyProteinGoal'] as num?, 20, 600, fallback: 165),
      dailyCarbsGoal: InputSanitizer.clampInt(map['dailyCarbsGoal'] as num?, 0, 1200, fallback: 220),
      dailyFatGoal: InputSanitizer.clampInt(map['dailyFatGoal'] as num?, 10, 400, fallback: 70),
      dailyWaterMlGoal: InputSanitizer.clampInt(map['dailyWaterMlGoal'] as num?, 500, 10000, fallback: 2500),
      dailyStepsGoal: InputSanitizer.clampInt(map['dailyStepsGoal'] as num?, 1000, 100000, fallback: 10000),
      weeklyCalorieGoal: InputSanitizer.clampInt(map['weeklyCalorieGoal'] as num?, 5600, 70000, fallback: 15400),
      weeklyProteinGoal: InputSanitizer.clampInt(map['weeklyProteinGoal'] as num?, 140, 4200, fallback: 1155),
      weeklyCarbsGoal: InputSanitizer.clampInt(map['weeklyCarbsGoal'] as num?, 0, 8400, fallback: 1540),
      weeklyFatGoal: InputSanitizer.clampInt(map['weeklyFatGoal'] as num?, 70, 2800, fallback: 490),
      alertOnCaloriesExceeded: (map['alertOnCaloriesExceeded'] as bool?) ?? true,
      alertOnProteinExceeded: (map['alertOnProteinExceeded'] as bool?) ?? false,
      alertOnCarbsExceeded: (map['alertOnCarbsExceeded'] as bool?) ?? true,
      alertOnFatExceeded: (map['alertOnFatExceeded'] as bool?) ?? true,
      alertOnWeeklyExceeded: (map['alertOnWeeklyExceeded'] as bool?) ?? true,
      warningThresholdPct: InputSanitizer.clampInt(map['warningThresholdPct'] as num?, 70, 100, fallback: 90),
      reminderEnabled: (map['reminderEnabled'] as bool?) ?? true,
      reminderHour: InputSanitizer.clampInt(map['reminderHour'] as num?, 0, 23, fallback: 20),
      healthConnectAutoAdapt: (map['healthConnectAutoAdapt'] as bool?) ?? true,
      updatedAt: InputSanitizer.cleanText(
        map['updatedAt'] as String?,
        maxLength: 64,
        fallback: DateTime.now().toUtc().toIso8601String(),
      ),
    );
  }
}

class FoodItem {
  const FoodItem({
    required this.id,
    required this.name,
    this.brand = '',
    this.barcode = '',
    required this.source,
    this.category = 'General',
    required this.servingLabel,
    this.servingGrams = 100,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    this.fiberG = 0,
    this.sugarG = 0,
    this.sodiumMg = 0,
    this.nutriGrade = '',
  });

  final String id;
  final String name;
  final String brand;
  final String barcode;
  final FoodSource source;
  final String category;
  final String servingLabel;
  final double servingGrams;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fiberG;
  final double sugarG;
  final double sodiumMg;
  final String nutriGrade;

  Map<String, dynamic> toCustomFoodMap(String ownerId) => {
        'ownerId': InputSanitizer.cleanText(ownerId, maxLength: 128),
        'name': InputSanitizer.cleanText(name, maxLength: 160, fallback: 'Unnamed Food'),
        'brand': InputSanitizer.cleanText(brand, maxLength: 120),
        'barcode': InputSanitizer.sanitizeBarcode(barcode),
        'source': source == FoodSource.sgFoodId
            ? 'sg_food_id'
            : (source == FoodSource.openFoodFacts ? 'open_food_facts' : 'custom'),
        'category': InputSanitizer.cleanText(category, maxLength: 80, fallback: 'General'),
        'servingLabel': InputSanitizer.cleanText(servingLabel, maxLength: 80, fallback: '1 serving'),
        'servingGrams': InputSanitizer.clampDouble(servingGrams, 0, 5000, fallback: 100),
        'calories': InputSanitizer.clampDouble(calories, 0, 10000),
        'proteinG': InputSanitizer.clampDouble(proteinG, 0, 1000),
        'carbsG': InputSanitizer.clampDouble(carbsG, 0, 2000),
        'fatG': InputSanitizer.clampDouble(fatG, 0, 1000),
        'fiberG': InputSanitizer.clampDouble(fiberG, 0, 300),
        'sugarG': InputSanitizer.clampDouble(sugarG, 0, 500),
        'sodiumMg': InputSanitizer.clampDouble(sodiumMg, 0, 30000),
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      };

  factory FoodItem.fromCustomFoodMap(String id, Map<String, dynamic> map) {
    return FoodItem(
      id: id,
      name: InputSanitizer.cleanText(map['name'] as String?, maxLength: 160, fallback: 'Food'),
      brand: InputSanitizer.cleanText(map['brand'] as String?, maxLength: 120),
      barcode: InputSanitizer.sanitizeBarcode(map['barcode'] as String?),
      source: FoodSource.fromId(map['source'] as String?),
      category: InputSanitizer.cleanText(map['category'] as String?, maxLength: 80, fallback: 'Saved'),
      servingLabel: InputSanitizer.cleanText(map['servingLabel'] as String?, maxLength: 80, fallback: '1 serving'),
      servingGrams: InputSanitizer.clampDouble(map['servingGrams'] as num?, 0, 5000, fallback: 100),
      calories: InputSanitizer.clampDouble(map['calories'] as num?, 0, 10000),
      proteinG: InputSanitizer.clampDouble(map['proteinG'] as num?, 0, 1000),
      carbsG: InputSanitizer.clampDouble(map['carbsG'] as num?, 0, 2000),
      fatG: InputSanitizer.clampDouble(map['fatG'] as num?, 0, 1000),
      fiberG: InputSanitizer.clampDouble(map['fiberG'] as num?, 0, 300),
      sugarG: InputSanitizer.clampDouble(map['sugarG'] as num?, 0, 500),
      sodiumMg: InputSanitizer.clampDouble(map['sodiumMg'] as num?, 0, 30000),
    );
  }
}

class MealEntry {
  const MealEntry({
    required this.id,
    required this.ownerId,
    required this.dateKey,
    required this.mealType,
    required this.foodName,
    this.brand = '',
    required this.source,
    this.barcode = '',
    required this.servingLabel,
    required this.servings,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    this.fiberG = 0,
    this.sugarG = 0,
    this.sodiumMg = 0,
    this.photoDataUrl = '',
    required this.loggedAt,
  });

  final String id;
  final String ownerId;
  final String dateKey;
  final MealType mealType;
  final String foodName;
  final String brand;
  final FoodSource source;
  final String barcode;
  final String servingLabel;
  final double servings;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fiberG;
  final double sugarG;
  final double sodiumMg;
  final String photoDataUrl;
  final String loggedAt;

  Map<String, dynamic> toMap() => {
        'ownerId': InputSanitizer.cleanText(ownerId, maxLength: 128),
        'dateKey': InputSanitizer.sanitizeDateKey(dateKey),
        'mealType': mealType.id,
        'foodName': InputSanitizer.cleanText(foodName, maxLength: 160, fallback: 'Meal'),
        'brand': InputSanitizer.cleanText(brand, maxLength: 120),
        'source': source.id,
        'barcode': InputSanitizer.sanitizeBarcode(barcode),
        'servingLabel': InputSanitizer.cleanText(servingLabel, maxLength: 80, fallback: '1 serving'),
        'servings': InputSanitizer.clampDouble(servings, 0.05, 50, fallback: 1),
        'calories': InputSanitizer.clampDouble(calories, 0, 15000),
        'proteinG': InputSanitizer.clampDouble(proteinG, 0, 1000),
        'carbsG': InputSanitizer.clampDouble(carbsG, 0, 2000),
        'fatG': InputSanitizer.clampDouble(fatG, 0, 1000),
        'fiberG': InputSanitizer.clampDouble(fiberG, 0, 300),
        'sugarG': InputSanitizer.clampDouble(sugarG, 0, 500),
        'sodiumMg': InputSanitizer.clampDouble(sodiumMg, 0, 30000),
        'photoDataUrl': InputSanitizer.sanitizePhotoDataUrl(photoDataUrl),
        'loggedAt': InputSanitizer.cleanText(loggedAt, maxLength: 64),
      };

  /// This entry with the documented bounds applied, exactly as a copy read
  /// back from the cloud would be.
  MealEntry sanitized() => MealEntry.fromMap(id, toMap());

  factory MealEntry.fromMap(String id, Map<String, dynamic> map) {
    return MealEntry(
      id: id,
      ownerId: InputSanitizer.cleanText(map['ownerId'] as String?, maxLength: 128),
      dateKey: InputSanitizer.sanitizeDateKey(map['dateKey'] as String?),
      mealType: MealType.fromId(map['mealType'] as String?),
      foodName: InputSanitizer.cleanText(map['foodName'] as String?, maxLength: 160, fallback: 'Meal'),
      brand: InputSanitizer.cleanText(map['brand'] as String?, maxLength: 120),
      source: FoodSource.fromId(map['source'] as String?),
      barcode: InputSanitizer.sanitizeBarcode(map['barcode'] as String?),
      servingLabel: InputSanitizer.cleanText(map['servingLabel'] as String?, maxLength: 80, fallback: '1 serving'),
      servings: InputSanitizer.clampDouble(map['servings'] as num?, 0.05, 50, fallback: 1),
      calories: InputSanitizer.clampDouble(map['calories'] as num?, 0, 15000),
      proteinG: InputSanitizer.clampDouble(map['proteinG'] as num?, 0, 1000),
      carbsG: InputSanitizer.clampDouble(map['carbsG'] as num?, 0, 2000),
      fatG: InputSanitizer.clampDouble(map['fatG'] as num?, 0, 1000),
      fiberG: InputSanitizer.clampDouble(map['fiberG'] as num?, 0, 300),
      sugarG: InputSanitizer.clampDouble(map['sugarG'] as num?, 0, 500),
      sodiumMg: InputSanitizer.clampDouble(map['sodiumMg'] as num?, 0, 30000),
      photoDataUrl: InputSanitizer.sanitizePhotoDataUrl(map['photoDataUrl'] as String?),
      loggedAt: InputSanitizer.cleanText(
        map['loggedAt'] as String?,
        maxLength: 64,
        fallback: DateTime.now().toUtc().toIso8601String(),
      ),
    );
  }
}

class BodyMetric {
  const BodyMetric({
    required this.id,
    required this.ownerId,
    required this.dateKey,
    required this.weightKg,
    this.bodyFatPct = 0,
    this.leanBodyMassKg = 0,
    this.bmi = 0,
    this.bmrKcal = 0,
    this.heightCm = 0,
    this.activeCaloriesKcal = 0,
    this.steps = 0,
    required this.source,
    required this.recordedAt,
  });

  final String id;
  final String ownerId;
  final String dateKey;
  final double weightKg;
  final double bodyFatPct;
  final double leanBodyMassKg;
  final double bmi;
  final double bmrKcal;
  final double heightCm;
  final double activeCaloriesKcal;
  final int steps;
  final String source; // 'health_connect' | 'manual'
  final String recordedAt;

  Map<String, dynamic> toMap() => {
        'ownerId': InputSanitizer.cleanText(ownerId, maxLength: 128),
        'dateKey': InputSanitizer.sanitizeDateKey(dateKey),
        'weightKg': InputSanitizer.clampDouble(weightKg, 25, 300, fallback: 70),
        'bodyFatPct': InputSanitizer.clampDouble(bodyFatPct, 0, 75),
        'leanBodyMassKg': InputSanitizer.clampDouble(leanBodyMassKg, 0, 200),
        'bmi': InputSanitizer.clampDouble(bmi, 0, 80),
        'bmrKcal': InputSanitizer.clampDouble(bmrKcal, 0, 6000),
        'heightCm': InputSanitizer.clampDouble(heightCm, 0, 260),
        'activeCaloriesKcal': InputSanitizer.clampDouble(activeCaloriesKcal, 0, 10000),
        'steps': InputSanitizer.clampInt(steps, 0, 150000),
        'source': source == 'health_connect' ? 'health_connect' : 'manual',
        'recordedAt': InputSanitizer.cleanText(recordedAt, maxLength: 64),
      };

  /// This metric with the documented bounds applied, exactly as a copy read
  /// back from the cloud would be.
  BodyMetric sanitized() => BodyMetric.fromMap(id, toMap());

  factory BodyMetric.fromMap(String id, Map<String, dynamic> map) {
    return BodyMetric(
      id: id,
      ownerId: InputSanitizer.cleanText(map['ownerId'] as String?, maxLength: 128),
      dateKey: InputSanitizer.sanitizeDateKey(map['dateKey'] as String?),
      weightKg: InputSanitizer.clampDouble(map['weightKg'] as num?, 25, 300, fallback: 70),
      bodyFatPct: InputSanitizer.clampDouble(map['bodyFatPct'] as num?, 0, 75),
      leanBodyMassKg: InputSanitizer.clampDouble(map['leanBodyMassKg'] as num?, 0, 200),
      bmi: InputSanitizer.clampDouble(map['bmi'] as num?, 0, 80),
      bmrKcal: InputSanitizer.clampDouble(map['bmrKcal'] as num?, 0, 6000),
      heightCm: InputSanitizer.clampDouble(map['heightCm'] as num?, 0, 260),
      activeCaloriesKcal: InputSanitizer.clampDouble(map['activeCaloriesKcal'] as num?, 0, 10000),
      steps: InputSanitizer.clampInt(map['steps'] as num?, 0, 150000),
      source: map['source'] == 'health_connect' ? 'health_connect' : 'manual',
      recordedAt: InputSanitizer.cleanText(
        map['recordedAt'] as String?,
        maxLength: 64,
        fallback: DateTime.now().toUtc().toIso8601String(),
      ),
    );
  }
}

class MacroAlert {
  const MacroAlert({
    required this.id,
    required this.ownerId,
    required this.dateKey,
    required this.scope,
    required this.nutrient,
    required this.severity,
    required this.message,
    required this.currentValue,
    required this.targetValue,
    this.dismissed = false,
    required this.createdAt,
  });

  final String id;
  final String ownerId;
  final String dateKey;
  final String scope; // 'daily' | 'weekly' | 'reminder'
  final String nutrient; // 'calories' | 'protein' | 'carbs' | 'fat' | 'water'
  final String severity; // 'warning' | 'exceeded' | 'reminder'
  final String message;
  final double currentValue;
  final double targetValue;
  final bool dismissed;
  final String createdAt;

  Map<String, dynamic> toMap() => {
        'ownerId': InputSanitizer.cleanText(ownerId, maxLength: 128),
        'dateKey': InputSanitizer.sanitizeDateKey(dateKey),
        'scope': ['daily', 'weekly', 'reminder'].contains(scope) ? scope : 'daily',
        'nutrient': ['calories', 'protein', 'carbs', 'fat', 'water'].contains(nutrient)
            ? nutrient
            : 'calories',
        'severity': ['warning', 'exceeded', 'reminder'].contains(severity)
            ? severity
            : 'warning',
        'message': InputSanitizer.cleanText(message, maxLength: 240, fallback: 'Macro alert'),
        'currentValue': InputSanitizer.clampDouble(currentValue, 0, 100000),
        'targetValue': InputSanitizer.clampDouble(targetValue, 0, 100000),
        'dismissed': dismissed,
        'createdAt': InputSanitizer.sanitizeIsoTime(createdAt),
      };

  factory MacroAlert.fromMap(String id, Map<String, dynamic> map) {
    return MacroAlert(
      id: id,
      ownerId: InputSanitizer.cleanText(map['ownerId'] as String?, maxLength: 128),
      dateKey: InputSanitizer.sanitizeDateKey(map['dateKey'] as String?),
      scope: ['daily', 'weekly', 'reminder'].contains(map['scope'])
          ? map['scope'] as String
          : 'daily',
      nutrient: ['calories', 'protein', 'carbs', 'fat', 'water'].contains(map['nutrient'])
          ? map['nutrient'] as String
          : 'calories',
      severity: ['warning', 'exceeded', 'reminder'].contains(map['severity'])
          ? map['severity'] as String
          : 'warning',
      message: InputSanitizer.cleanText(map['message'] as String?, maxLength: 240, fallback: 'Macro alert'),
      currentValue: InputSanitizer.clampDouble(map['currentValue'] as num?, 0, 100000),
      targetValue: InputSanitizer.clampDouble(map['targetValue'] as num?, 0, 100000),
      dismissed: (map['dismissed'] as bool?) ?? false,
      createdAt: InputSanitizer.cleanText(
        map['createdAt'] as String?,
        maxLength: 64,
        fallback: DateTime.now().toUtc().toIso8601String(),
      ),
    );
  }
}

class MacroTotals {
  const MacroTotals({
    this.calories = 0,
    this.proteinG = 0,
    this.carbsG = 0,
    this.fatG = 0,
    this.fiberG = 0,
    this.sugarG = 0,
    this.sodiumMg = 0,
  });

  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fiberG;
  final double sugarG;
  final double sodiumMg;

  static MacroTotals fromEntries(Iterable<MealEntry> entries) {
    double cal = 0, p = 0, c = 0, f = 0, fib = 0, sug = 0, sod = 0;
    for (final e in entries) {
      cal += e.calories;
      p += e.proteinG;
      c += e.carbsG;
      f += e.fatG;
      fib += e.fiberG;
      sug += e.sugarG;
      sod += e.sodiumMg;
    }
    return MacroTotals(
      calories: cal,
      proteinG: p,
      carbsG: c,
      fatG: f,
      fiberG: fib,
      sugarG: sug,
      sodiumMg: sod,
    );
  }
}
