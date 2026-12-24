import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase/firebase_config.dart';
import '../models/nutrition_models.dart';
import 'food_database_service.dart';
import 'health_connect_service.dart';
import 'meal_photo_analyzer.dart';
import 'notification_service.dart';

enum SyncStatus { signedOut, syncing, synced, error }

class NutritionStore extends ChangeNotifier {
  NutritionStore({
    FoodDatabaseService? foodDb,
    HealthConnectService? healthConnect,
    NotificationService? notifications,
    MealPhotoAnalyzerService? photoAnalyzer,
    this.enableFirebase = true,
  })  : foodDb = foodDb ?? FoodDatabaseService(),
        healthConnect = healthConnect ?? HealthConnectService(),
        notifications = notifications ?? NotificationService(),
        photoAnalyzer = photoAnalyzer ?? MealPhotoAnalyzerService() {
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  final FoodDatabaseService foodDb;
  final HealthConnectService healthConnect;
  final NotificationService notifications;
  final MealPhotoAnalyzerService photoAnalyzer;
  final bool enableFirebase;

  FirebaseAuth? _auth;
  FirebaseFirestore? _db;

  bool _initialized = false;
  bool _disposed = false;
  User? _user;
  SyncStatus _syncStatus = SyncStatus.signedOut;
  String? _statusMessage;
  bool _popupFallbackNeeded = false;
  late DateTime _selectedDate;

  UserProfile _profile = UserProfile.defaults();
  List<MealEntry> _allMeals = const [];
  Map<String, int> _hydrationByDate = const {};
  List<BodyMetric> _bodyMetrics = const [];
  List<FoodItem> _savedFoods = const [];
  List<MacroAlert> _alerts = const [];

  StreamSubscription<User?>? _authSub;
  final List<StreamSubscription<dynamic>> _firestoreSubs = [];

  User? get user => _user;
  bool get isSignedIn => _user != null;
  SyncStatus get syncStatus => _syncStatus;
  String? get statusMessage => _statusMessage;
  bool get popupFallbackNeeded => _popupFallbackNeeded;
  DateTime get selectedDate => _selectedDate;
  String get selectedDateKey => InputSanitizer.formatDateKey(_selectedDate);
  UserProfile get profile => _profile;
  List<MealEntry> get allMeals => _allMeals;
  List<BodyMetric> get bodyMetrics => _bodyMetrics;
  List<FoodItem> get savedFoods => _savedFoods;
  List<MacroAlert> get alerts => _alerts;

  List<MacroAlert> get activeAlerts =>
      _alerts.where((a) => !a.dismissed).toList();

  List<MealEntry> get selectedDayMeals =>
      _allMeals.where((m) => m.dateKey == selectedDateKey).toList();

  MacroTotals get selectedDayTotals => MacroTotals.fromEntries(selectedDayMeals);

  int get selectedDayWaterMl => _hydrationByDate[selectedDateKey] ?? 0;

  BodyMetric? get latestBodyMetric =>
      _bodyMetrics.isEmpty ? null : _bodyMetrics.first;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Current Monday..Sunday week totals containing [selectedDate].
  MacroTotals get currentWeekTotals {
    final startOfWeek = _weekStart(_selectedDate);
    final endOfWeek = DateTime(
      startOfWeek.year,
      startOfWeek.month,
      startOfWeek.day + 6,
    );
    final startKey = InputSanitizer.formatDateKey(startOfWeek);
    final endKey = InputSanitizer.formatDateKey(endOfWeek);
    final weekMeals = _allMeals.where(
      (m) => m.dateKey.compareTo(startKey) >= 0 && m.dateKey.compareTo(endKey) <= 0,
    );
    return MacroTotals.fromEntries(weekMeals);
  }

  /// DST-safe daily calorie series for the past [days] days ending at [selectedDate].
  List<({String dateKey, String label, double calories, double proteinG})>
      calorieSeries(int days) {
    final points =
        <({String dateKey, String label, double calories, double proteinG})>[];
    const weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    for (int i = days - 1; i >= 0; i--) {
      final d = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day - i,
      );
      final key = InputSanitizer.formatDateKey(d);
      final totals = MacroTotals.fromEntries(_allMeals.where((m) => m.dateKey == key));
      final label = days <= 7 ? weekdays[d.weekday - 1] : '${d.day}';
      points.add((
        dateKey: key,
        label: label,
        calories: totals.calories,
        proteinG: totals.proteinG,
      ));
    }
    return points;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    await notifications.initialize();
    await photoAnalyzer.loadSavedGeminiKey();
    _safeNotify();
    if (!enableFirebase) return;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: AppFirebaseConfig.currentPlatform);
      }
      _auth = FirebaseAuth.instance;
      _db = FirebaseFirestore.instanceFor(
        app: Firebase.app(),
        databaseId: AppFirebaseConfig.firestoreDatabaseId,
      );

      _authSub = _auth!.authStateChanges().listen(_onAuthChanged);
    } catch (_) {
      _syncStatus = SyncStatus.error;
      _statusMessage = 'Cloud sync unavailable right now.';
      _safeNotify();
    }
  }

  void _onAuthChanged(User? nextUser) {
    _cancelFirestoreSubs();
    _user = nextUser;
    _popupFallbackNeeded = false;

    if (nextUser == null) {
      _syncStatus = SyncStatus.signedOut;
      _statusMessage = 'Sign in with Google to sync across devices.';
      _profile = UserProfile.defaults();
      _allMeals = const [];
      _hydrationByDate = const {};
      _bodyMetrics = const [];
      _savedFoods = const [];
      _alerts = const [];
      _safeNotify();
      return;
    }

    _syncStatus = SyncStatus.syncing;
    _statusMessage = 'Syncing with cloud...';
    _safeNotify();
    _attachFirestoreListeners(nextUser);
  }

  void _attachFirestoreListeners(User user) {
    final db = _db;
    if (db == null) return;

    _firestoreSubs.add(
      db.collection('userProfiles').doc(user.uid).snapshots().listen(
        (snap) {
          if (snap.exists && snap.data() != null) {
            _profile = UserProfile.fromMap(snap.data()!);
          } else {
            _profile = UserProfile.defaults(
              ownerId: user.uid,
              displayName: user.displayName ?? '',
              email: user.email ?? '',
            );
          }
          _syncStatus = SyncStatus.synced;
          _statusMessage = 'Cloud synced';
          _safeNotify();
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.get,
            'userProfiles/${user.uid}',
            currentUser: user,
          );
          _syncStatus = SyncStatus.error;
          _statusMessage = 'Sync permission error.';
          _safeNotify();
        },
      ),
    );

    _firestoreSubs.add(
      db
          .collection('mealEntries')
          .where('ownerId', isEqualTo: user.uid)
          .limit(200)
          .snapshots()
          .listen(
        (snap) {
          final list = snap.docs
              .map((d) => MealEntry.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
          _allMeals = list;
          _syncStatus = SyncStatus.synced;
          _safeNotify();
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.list,
            'mealEntries',
            currentUser: user,
          );
        },
      ),
    );

    _firestoreSubs.add(
      db
          .collection('hydrationLogs')
          .where('ownerId', isEqualTo: user.uid)
          .limit(60)
          .snapshots()
          .listen(
        (snap) {
          final next = <String, int>{};
          for (final d in snap.docs) {
            final data = d.data();
            final dk = InputSanitizer.sanitizeDateKey(
              InputSanitizer.safeString(data['dateKey']),
            );
            final ml = InputSanitizer.clampInt(
              InputSanitizer.safeNum(data['waterMl']),
              0,
              20000,
            );
            next[dk] = ml;
          }
          _hydrationByDate = next;
          _safeNotify();
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.list,
            'hydrationLogs',
            currentUser: user,
          );
        },
      ),
    );

    _firestoreSubs.add(
      db
          .collection('bodyMetrics')
          .where('ownerId', isEqualTo: user.uid)
          .limit(90)
          .snapshots()
          .listen(
        (snap) {
          final list = snap.docs
              .map((d) => BodyMetric.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
          _bodyMetrics = list;
          _safeNotify();
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.list,
            'bodyMetrics',
            currentUser: user,
          );
        },
      ),
    );

    _firestoreSubs.add(
      db
          .collection('customFoods')
          .where('ownerId', isEqualTo: user.uid)
          .limit(200)
          .snapshots()
          .listen(
        (snap) {
          final list = snap.docs
              .map((d) => FoodItem.fromCustomFoodMap(d.id, d.data()))
              .toList();
          _savedFoods = list;
          _safeNotify();
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.list,
            'customFoods',
            currentUser: user,
          );
        },
      ),
    );

    _firestoreSubs.add(
      db
          .collection('macroAlerts')
          .where('ownerId', isEqualTo: user.uid)
          .limit(60)
          .snapshots()
          .listen(
        (snap) {
          final list = snap.docs
              .map((d) => MacroAlert.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          _alerts = list;
          _safeNotify();
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.list,
            'macroAlerts',
            currentUser: user,
          );
        },
      ),
    );
  }

  void _cancelFirestoreSubs() {
    for (final s in _firestoreSubs) {
      s.cancel();
    }
    _firestoreSubs.clear();
  }

  void selectDate(DateTime date) {
    _selectedDate = DateTime(date.year, date.month, date.day);
    _safeNotify();
  }

  Future<bool> signInWithGoogle() async {
    if (!enableFirebase || _auth == null) return false;
    try {
      _syncStatus = SyncStatus.syncing;
      _popupFallbackNeeded = false;
      _safeNotify();

      final provider = GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});
      if (kIsWeb) {
        await _auth!.signInWithPopup(provider);
      } else {
        await _auth!.signInWithProvider(provider);
      }
      return _auth!.currentUser != null;
    } on FirebaseAuthException catch (e) {
      _syncStatus = SyncStatus.signedOut;
      if (const {
        'popup-blocked',
        'popup-closed-by-user',
        'cancelled-popup-request',
        'unauthorized-domain',
      }.contains(e.code)) {
        _popupFallbackNeeded = true;
      }
      _statusMessage = 'Sign-in could not complete (${e.code}).';
      _safeNotify();
      return false;
    } catch (_) {
      _syncStatus = SyncStatus.error;
      _statusMessage = 'Sign-in failed. Please try again.';
      _safeNotify();
      return false;
    }
  }

  Future<void> signOut() async {
    await photoAnalyzer.clearSavedGeminiKey();
    if (_auth != null) {
      await _auth!.signOut();
    }
    _safeNotify();
  }

  Future<User?> _ensureAuthenticatedForWrite() async {
    if (!enableFirebase) return null;
    if (_auth?.currentUser != null) return _auth!.currentUser;
    final ok = await signInWithGoogle();
    return ok ? _auth?.currentUser : null;
  }

  Future<List<MacroAlert>> logFood({
    required FoodItem food,
    required MealType mealType,
    double servings = 1.0,
    String photoDataUrl = '',
    bool cacheFoodInLibrary = false,
  }) async {
    final user = await _ensureAuthenticatedForWrite();
    if (enableFirebase && user == null) return const [];

    final uid = user?.uid ?? 'local';
    final cleanServings = InputSanitizer.clampDouble(servings, 0.05, 50, fallback: 1.0);
    final cleanBarcode = InputSanitizer.sanitizeBarcode(food.barcode);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final entry = MealEntry(
      id: '${uid}_meal_${DateTime.now().microsecondsSinceEpoch}',
      ownerId: user?.uid ?? '',
      dateKey: selectedDateKey,
      mealType: mealType,
      foodName: food.name,
      brand: food.brand,
      source: photoDataUrl.isNotEmpty
          ? FoodSource.photo
          : (cleanBarcode.isNotEmpty ? FoodSource.barcode : food.source),
      barcode: cleanBarcode,
      servingLabel: food.servingLabel,
      servings: cleanServings,
      calories: food.calories * cleanServings,
      proteinG: food.proteinG * cleanServings,
      carbsG: food.carbsG * cleanServings,
      fatG: food.fatG * cleanServings,
      fiberG: food.fiberG * cleanServings,
      sugarG: food.sugarG * cleanServings,
      sodiumMg: food.sodiumMg * cleanServings,
      photoDataUrl: photoDataUrl,
      loggedAt: nowIso,
    ).sanitized();

    if (_db != null && user != null) {
      try {
        await _db!.collection('mealEntries').doc(entry.id).set(entry.toMap());
        final alreadyCached = cleanBarcode.isNotEmpty &&
            _savedFoods.any((f) => f.barcode == cleanBarcode);
        if ((cacheFoodInLibrary || cleanBarcode.isNotEmpty) && !alreadyCached) {
          await saveCustomFood(food, skipAuthPrompt: true);
        }
      } catch (err) {
        FirestoreErrorInfo.logAndFormat(
          err,
          FirestoreOperationType.create,
          'mealEntries/${entry.id}',
          currentUser: user,
        );
        rethrow;
      }
    } else {
      _allMeals = [entry, ..._allMeals];
      _safeNotify();
    }

    final nextMeals = _allMeals.any((m) => m.id == entry.id)
        ? _allMeals
        : [entry, ..._allMeals];
    final nextDayTotals = MacroTotals.fromEntries(
      nextMeals.where((m) => m.dateKey == selectedDateKey),
    );
    final weekStart = _weekStart(_selectedDate);
    final startKey = InputSanitizer.formatDateKey(weekStart);
    final endKey = InputSanitizer.formatDateKey(
      DateTime(weekStart.year, weekStart.month, weekStart.day + 6),
    );
    final nextWeekTotals = MacroTotals.fromEntries(
      nextMeals.where(
        (m) => m.dateKey.compareTo(startKey) >= 0 && m.dateKey.compareTo(endKey) <= 0,
      ),
    );

    final triggered = MacroAlertEvaluator.evaluate(
      ownerId: user?.uid ?? '',
      dateKey: selectedDateKey,
      profile: _profile,
      dailyTotals: nextDayTotals,
      weeklyTotals: nextWeekTotals,
      existingAlerts: _alerts,
    );

    for (final alert in triggered) {
      await notifications.showMacroAlert(alert);
      if (_db != null && user != null) {
        try {
          await _db!.collection('macroAlerts').doc(alert.id).set(alert.toMap());
        } catch (err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.create,
            'macroAlerts/${alert.id}',
            currentUser: user,
          );
        }
      } else {
        _alerts = [alert, ..._alerts];
      }
    }
    _safeNotify();
    return triggered;
  }

  Future<void> deleteMeal(MealEntry entry) async {
    if (enableFirebase && _user == null) return;
    if (_db != null && _user != null) {
      try {
        await _db!.collection('mealEntries').doc(entry.id).delete();
      } catch (err) {
        FirestoreErrorInfo.logAndFormat(
          err,
          FirestoreOperationType.delete,
          'mealEntries/${entry.id}',
          currentUser: _user,
        );
        rethrow;
      }
    } else {
      _allMeals = _allMeals.where((m) => m.id != entry.id).toList();
      _safeNotify();
    }
  }

  Future<bool> addWater(int deltaMl) async {
    final user = await _ensureAuthenticatedForWrite();
    if (enableFirebase && user == null) return false;

    final uid = user?.uid ?? '';
    final nextMl = InputSanitizer.clampInt(
      selectedDayWaterMl + deltaMl,
      0,
      20000,
    );
    final docId = '${uid}_$selectedDateKey';

    if (_db != null && user != null) {
      try {
        await _db!.collection('hydrationLogs').doc(docId).set({
          'ownerId': uid,
          'dateKey': selectedDateKey,
          'waterMl': nextMl,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        });
      } catch (err) {
        FirestoreErrorInfo.logAndFormat(
          err,
          FirestoreOperationType.write,
          'hydrationLogs/$docId',
          currentUser: user,
        );
        rethrow;
      }
    } else {
      _hydrationByDate = {..._hydrationByDate, selectedDateKey: nextMl};
      _safeNotify();
    }
    return true;
  }

  Future<bool> saveProfile(UserProfile updated) async {
    final user = await _ensureAuthenticatedForWrite();
    if (enableFirebase && user == null) return false;

    final uid = user?.uid ?? '';
    final next = updated.copyWith(
      ownerId: uid,
      displayName: updated.displayName.isEmpty
          ? (user?.displayName ?? '')
          : updated.displayName,
      email: updated.email.isEmpty ? (user?.email ?? '') : updated.email,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    ).sanitized();

    if (_db != null && user != null) {
      try {
        await _db!.collection('userProfiles').doc(uid).set(next.toMap());
      } catch (err) {
        FirestoreErrorInfo.logAndFormat(
          err,
          FirestoreOperationType.write,
          'userProfiles/$uid',
          currentUser: user,
        );
        rethrow;
      }
    } else {
      _profile = next;
      _safeNotify();
    }
    return true;
  }

  Future<bool> saveBodyMetric(
    BodyMetric metric, {
    bool adaptGoalsIfEnabled = true,
  }) async {
    final user = await _ensureAuthenticatedForWrite();
    if (enableFirebase && user == null) return false;

    final uid = user?.uid ?? 'local';
    final rawId = metric.id;
    final docId = rawId.startsWith('${uid}_')
        ? rawId
        : '${uid}_bm_${DateTime.now().microsecondsSinceEpoch}';

    final normalized = BodyMetric(
      id: docId,
      ownerId: user?.uid ?? '',
      dateKey: metric.dateKey,
      weightKg: metric.weightKg,
      bodyFatPct: metric.bodyFatPct,
      leanBodyMassKg: metric.leanBodyMassKg,
      bmi: metric.bmi,
      bmrKcal: metric.bmrKcal,
      heightCm: metric.heightCm,
      activeCaloriesKcal: metric.activeCaloriesKcal,
      steps: metric.steps,
      source: metric.source,
      recordedAt: metric.recordedAt,
    ).sanitized();

    if (_db != null && user != null) {
      try {
        await _db!.collection('bodyMetrics').doc(normalized.id).set(normalized.toMap());
      } catch (err) {
        FirestoreErrorInfo.logAndFormat(
          err,
          FirestoreOperationType.create,
          'bodyMetrics/${normalized.id}',
          currentUser: user,
        );
        rethrow;
      }
    } else {
      _bodyMetrics = [
        normalized,
        ..._bodyMetrics.where((m) => m.id != normalized.id),
      ];
      _safeNotify();
    }

    if (adaptGoalsIfEnabled && _profile.healthConnectAutoAdapt) {
      final adapted = FitnessGoalCalculator.adaptProfileFromMetric(
        current: _profile,
        metric: normalized,
      );
      await saveProfile(adapted);
    }
    return true;
  }

  Future<HealthSyncOutcome> syncHealthConnect() async {
    final user = await _ensureAuthenticatedForWrite();
    if (enableFirebase && user == null) {
      return const HealthSyncOutcome(
        success: false,
        message: 'Sign in with Google first so Health Connect metrics sync to your account.',
      );
    }
    final outcome = await healthConnect.syncFromGoogleHealth(
      ownerId: user?.uid ?? '',
      currentProfile: _profile,
      lastKnownWeightKg: latestBodyMetric?.weightKg,
    );
    if (outcome.success && outcome.metric != null) {
      await saveBodyMetric(
        outcome.metric!,
        adaptGoalsIfEnabled: _profile.healthConnectAutoAdapt,
      );
    }
    return outcome;
  }

  Future<bool> saveCustomFood(FoodItem item, {bool skipAuthPrompt = false}) async {
    final user = skipAuthPrompt
        ? _auth?.currentUser
        : await _ensureAuthenticatedForWrite();
    if (enableFirebase && user == null) return false;

    final uid = user?.uid ?? 'local';
    final cleanBarcode = InputSanitizer.sanitizeBarcode(item.barcode);
    final docId = cleanBarcode.isNotEmpty
        ? '${uid}_bc_$cleanBarcode'
        : '${uid}_food_${DateTime.now().microsecondsSinceEpoch}';

    if (_db != null && user != null) {
      try {
        await _db!.collection('customFoods').doc(docId).set(item.toCustomFoodMap(user.uid));
      } catch (err) {
        FirestoreErrorInfo.logAndFormat(
          err,
          FirestoreOperationType.write,
          'customFoods/$docId',
          currentUser: user,
        );
        rethrow;
      }
    } else {
      _savedFoods = [item, ..._savedFoods.where((f) => f.id != item.id)];
      _safeNotify();
    }
    return true;
  }

  Future<void> dismissAlert(MacroAlert alert) async {
    if (enableFirebase && _user == null) return;
    if (_db != null && _user != null) {
      try {
        await _db!
            .collection('macroAlerts')
            .doc(alert.id)
            .update({'dismissed': true});
      } catch (err) {
        FirestoreErrorInfo.logAndFormat(
          err,
          FirestoreOperationType.update,
          'macroAlerts/${alert.id}',
          currentUser: _user,
        );
      }
    } else {
      _alerts = _alerts
          .map((a) => a.id == alert.id
              ? MacroAlert(
                  id: a.id,
                  ownerId: a.ownerId,
                  dateKey: a.dateKey,
                  scope: a.scope,
                  nutrient: a.nutrient,
                  severity: a.severity,
                  message: a.message,
                  currentValue: a.currentValue,
                  targetValue: a.targetValue,
                  dismissed: true,
                  createdAt: a.createdAt,
                )
              : a)
          .toList();
      _safeNotify();
    }
  }

  static DateTime _weekStart(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    return DateTime(
      normalized.year,
      normalized.month,
      normalized.day - (normalized.weekday - 1),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _authSub?.cancel();
    _cancelFirestoreSubs();
    foodDb.dispose();
    photoAnalyzer.dispose();
    super.dispose();
  }
}
