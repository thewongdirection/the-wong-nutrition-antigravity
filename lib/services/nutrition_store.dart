import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase/firebase_config.dart';
import '../firebase/owner_records.dart';
import '../models/nutrition_models.dart';
import 'backup/account_notice.dart';
import 'backup/account_reset_service.dart';
import 'backup/backup_data_source.dart';
import 'backup/backup_service.dart';
import 'backup/backup_snapshot.dart';
import 'backup/drive_auth.dart';
import 'backup/drive_backup_client.dart';
import 'backup/drive_session.dart';
import 'backup/http_drive_backup_client.dart';
import 'backup/past_data_service.dart';
import 'backup/restore_service.dart';
import 'backup/store_backup_source.dart';
import 'backup/tombstone_log.dart';
import 'device_settings.dart';
import 'food_database_service.dart';
import 'health/active_energy_reader.dart';
import 'health/burned_calories_service.dart';
import 'health/calorie_budget.dart';
import 'health/health_connect_active_energy_reader.dart';
import 'health/health_connect_writer.dart';
import 'health/health_write_service.dart';
import 'health/health_writer.dart';
import 'health/store_health_source.dart';
import 'health_connect_service.dart';
import 'local_settings_store.dart';
import 'meal_photo_analyzer.dart';
import 'notification_service.dart';

enum SyncStatus { signedOut, syncing, synced, error }

class NutritionStore extends ChangeNotifier {
  NutritionStore({
    FoodDatabaseService? foodDb,
    HealthConnectService? healthConnect,
    NotificationService? notifications,
    MealPhotoAnalyzerService? photoAnalyzer,
    HealthWriter? healthWriter,
    ActiveEnergyReader? activeEnergyReader,
    LocalSettingsStore? settingsStore,
    DriveAuth? driveAuth,
    DriveBackupClient? driveClient,
    Duration backupDebounce = const Duration(seconds: 20),
    this.enableFirebase = true,
  })  : foodDb = foodDb ?? FoodDatabaseService(),
        healthConnect = healthConnect ?? HealthConnectService(),
        notifications = notifications ?? NotificationService(),
        photoAnalyzer = photoAnalyzer ?? MealPhotoAnalyzerService() {
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);

    final settings = DeviceSettings(settingsStore ?? SecureLocalSettingsStore());
    final tombstones = TombstoneLog(settings);
    final source = StoreBackupSource(this);
    healthWrite = HealthWriteService(
      writer: healthWriter ?? HealthConnectWriter(),
      settings: settings,
      source: StoreHealthSource(this),
    );
    burned = BurnedCaloriesService(
      reader: activeEnergyReader ?? HealthConnectActiveEnergyReader(),
      settings: settings,
    )..addListener(_safeNotify);
    _driveSession = DriveSession(
      auth: driveAuth ??
          (enableFirebase ? FirebaseDriveAuth(() => _auth) : const UnsupportedDriveAuth()),
      client: driveClient ?? HttpDriveBackupClient(),
    );
    backup = BackupService(
      session: _driveSession,
      source: source,
      settings: settings,
      tombstones: tombstones,
      debounce: backupDebounce,
    );
    restore = RestoreService(
      session: _driveSession,
      source: source,
      settings: settings,
      tombstones: tombstones,
    );
    pastData = PastDataService(
      session: _driveSession,
      source: source,
      eraser: source,
      settings: settings,
      tombstones: tombstones,
      restore: restore,
    );
    accountReset = AccountResetService(
      session: _driveSession,
      source: source,
      eraser: source,
      settings: settings,
      tombstones: tombstones,
      backup: backup,
      restore: restore,
      pastData: pastData,
      healthWrite: healthWrite,
    );
  }

  /// How long after a sign-in the first cloud sync may take before the
  /// check for existing records goes ahead with what has arrived.
  static const Duration _firstSyncTimeout = Duration(seconds: 10);

  /// The account's collections that must have arrived once for the first
  /// cloud sync to count as settled.
  static const Set<String> _syncedCollections = {
    'userProfiles',
    BackupCollection.meals,
    BackupCollection.hydration,
    BackupCollection.bodyMetrics,
    BackupCollection.savedFoods,
  };

  final FoodDatabaseService foodDb;
  final HealthConnectService healthConnect;
  final NotificationService notifications;
  final MealPhotoAnalyzerService photoAnalyzer;
  final bool enableFirebase;

  /// Copies meals and water to Health Connect while its switch is on.
  late final HealthWriteService healthWrite;

  /// Calories burned by activity, read from Health Connect.
  late final BurnedCaloriesService burned;

  /// Saves the account's records to its Google Drive while its switch is on.
  late final BackupService backup;

  /// Finds the account's Drive backup and restores from it.
  late final RestoreService restore;

  /// Looks for past data in the account after a sign-in and remembers what
  /// was chosen: restore it or start fresh.
  late final PastDataService pastData;

  /// "Start fresh": removes everything the account holds.
  late final AccountResetService accountReset;
  late final DriveSession _driveSession;

  /// A one-time line about records found in the account after a sign-in,
  /// for an account whose past-data choice was already made on this device.
  /// The app shows it and then sets it back to null.
  final ValueNotifier<String?> signInNotice = ValueNotifier(null);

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
  bool _profileSaved = false;
  List<MealEntry> _allMeals = const [];
  Map<String, int> _hydrationByDate = const {};
  Map<String, String> _hydrationUpdatedAt = const {};

  /// The cloud documents behind each day's water total, for removing them.
  Map<String, List<String>> _hydrationDocIds = const {};
  List<BodyMetric> _bodyMetrics = const [];
  List<FoodItem> _savedFoods = const [];
  List<MacroAlert> _alerts = const [];

  StreamSubscription<User?>? _authSub;
  final List<StreamSubscription<dynamic>> _firestoreSubs = [];

  final Set<String> _collectionsLoaded = {};
  final Set<String> _collectionsComplete = {};
  Timer? _firstSyncTimer;
  bool _firstSyncSettled = false;
  bool _signInCheckPending = false;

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

  int get selectedDayWaterMl => waterMlOn(selectedDateKey);

  /// The water total of [dateKey] in ml; 0 when there is none.
  int waterMlOn(String dateKey) => _hydrationByDate[dateKey] ?? 0;

  /// Whether the account's records are all here: always with cloud sync
  /// off, and once the first cloud sync has settled with it on.
  bool get accountRecordsLoaded => !enableFirebase || _firstSyncSettled;

  /// Whether every collection really arrived. Unlike [accountRecordsLoaded]
  /// it stays false when the first sync timed out or part of it failed.
  bool get hasAllAccountRecords =>
      !enableFirebase || _collectionsComplete.containsAll(_syncedCollections);

  BodyMetric? get latestBodyMetric =>
      _bodyMetrics.isEmpty ? null : _bodyMetrics.first;

  /// The account backup and restore work for: the signed-in user, or the
  /// single local account when cloud sync is off.
  String? get backupOwnerId => enableFirebase ? _user?.uid : 'local';

  /// Everything the account holds, as a backup records it.
  AccountRecords get backupRecords => AccountRecords(
        profile: _profileSaved ? _profile : null,
        meals: _allMeals,
        hydration: [
          for (final day in _hydrationByDate.entries)
            HydrationRecord(
              dateKey: day.key,
              waterMl: day.value,
              updatedAt: _hydrationUpdatedAt[day.key] ?? '',
            ),
        ],
        bodyMetrics: _bodyMetrics,
        savedFoods: _savedFoods,
      );

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Whether the calorie goal already holds an allowance for activity. With
  /// auto-adapt on, every saved body measurement re-derives the goal from
  /// basal plus active energy, so from the first measurement on it does.
  bool get goalIncludesActivity =>
      _profile.healthConnectAutoAdapt && _bodyMetrics.isNotEmpty;

  /// The selected day's calories: eaten, burned and what is left.
  CalorieBudget get selectedDayBudget => CalorieBudget.of(
        goal: _profile.dailyCalorieGoal,
        eaten: selectedDayTotals.calories,
        burned: burned.kcalFor(selectedDateKey),
        goalIncludesActivity: goalIncludesActivity,
      );

  /// The same for the Monday..Sunday week containing [selectedDate], with
  /// burned summed over the days that have a figure.
  CalorieBudget get currentWeekBudget {
    final start = _weekStart(_selectedDate);
    return CalorieBudget.of(
      goal: _profile.weeklyCalorieGoal,
      eaten: currentWeekTotals.calories,
      burned: burned.totalFor([
        for (var i = 0; i < 7; i++)
          InputSanitizer.formatDateKey(DateTime(start.year, start.month, start.day + i)),
      ]),
      goalIncludesActivity: goalIncludesActivity,
    );
  }

  /// Reads the selected day's burned calories again. Not forced, a day read
  /// in the last 15 minutes is left alone. Never asks for permission.
  Future<void> refreshBurned({bool force = false}) =>
      burned.refresh(ownerId: backupOwnerId, day: _selectedDate, force: force);

  /// Asks for permission to read active calories, from the Today button.
  Future<void> allowActivityData() =>
      burned.requestAccess(ownerId: backupOwnerId, day: _selectedDate);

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

  Future<void>? _deviceSettingsLoad;

  /// Reads the two device-local switches (Health Connect writing and Drive
  /// backup). [initialize] starts this without waiting for it, so slow or
  /// missing device storage can never hold up the app's start.
  Future<void> loadDeviceSettings() => _deviceSettingsLoad ??= () async {
        await healthWrite.load();
        await backup.load();
      }();

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    await notifications.initialize();
    await photoAnalyzer.loadSavedGeminiKey();
    unawaited(loadDeviceSettings());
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

  /// Starts a new Drive session when the account changes, so the previous
  /// account's token, running backup, restore offer and notice all end.
  void _switchBackupAccount(String? ownerId) {
    if (!_driveSession.switchAccount(ownerId)) return;
    _signInCheckPending = false;
    if (!_disposed) signInNotice.value = null;
    backup.accountChanged();
    restore.accountChanged();
    pastData.accountChanged();
  }

  void _onAuthChanged(User? nextUser) {
    _cancelFirestoreSubs();
    _user = nextUser;
    _popupFallbackNeeded = false;
    _switchBackupAccount(nextUser?.uid);
    // Sign-out ends the Drive session before this event arrives, so the
    // status line is brought up to date here as well.
    backup.refreshStatus();
    unawaited(refreshBurned(force: true));
    // Shows this account's count of changes waiting for Health Connect;
    // they are written once its records have loaded.
    unawaited(healthWrite.retryWaiting());

    if (nextUser == null) {
      _syncStatus = SyncStatus.signedOut;
      _statusMessage = 'Sign in with Google to sync across devices.';
      _profile = UserProfile.defaults();
      _profileSaved = false;
      _allMeals = const [];
      _hydrationByDate = const {};
      _hydrationUpdatedAt = const {};
      _hydrationDocIds = const {};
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
    _firstSyncTimer = Timer(_firstSyncTimeout, _settleFirstSync);

    _firestoreSubs.add(
      db.collection('userProfiles').doc(user.uid).snapshots().listen(
        (snap) {
          _profileSaved = snap.exists && snap.data() != null;
          if (_profileSaved) {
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
          _markLoaded('userProfiles', complete: !(!snap.exists && snap.metadata.isFromCache));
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
          _markLoaded('userProfiles', complete: false);
        },
      ),
    );

    _firestoreSubs.add(
      ownerRecords(db, 'mealEntries', user.uid).snapshots().listen(
        (snap) {
          final list = snap.docs
              .map((d) => MealEntry.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
          _allMeals = list;
          _syncStatus = SyncStatus.synced;
          _safeNotify();
          _markLoaded(BackupCollection.meals, complete: !(snap.docs.isEmpty && snap.metadata.isFromCache));
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.list,
            'mealEntries',
            currentUser: user,
          );
          _markLoaded(BackupCollection.meals, complete: false);
        },
      ),
    );

    _firestoreSubs.add(
      ownerRecords(db, 'hydrationLogs', user.uid).snapshots().listen(
        (snap) {
          final next = <String, int>{};
          final updatedAt = <String, String>{};
          final docIds = <String, List<String>>{};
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
            updatedAt[dk] = InputSanitizer.safeString(data['updatedAt']) ?? '';
            (docIds[dk] ??= []).add(d.id);
          }
          _hydrationByDate = next;
          _hydrationUpdatedAt = updatedAt;
          _hydrationDocIds = docIds;
          _safeNotify();
          _markLoaded(BackupCollection.hydration, complete: !(snap.docs.isEmpty && snap.metadata.isFromCache));
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.list,
            'hydrationLogs',
            currentUser: user,
          );
          _markLoaded(BackupCollection.hydration, complete: false);
        },
      ),
    );

    _firestoreSubs.add(
      ownerRecords(db, 'bodyMetrics', user.uid).snapshots().listen(
        (snap) {
          final list = snap.docs
              .map((d) => BodyMetric.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
          _bodyMetrics = list;
          _safeNotify();
          _markLoaded(BackupCollection.bodyMetrics, complete: !(snap.docs.isEmpty && snap.metadata.isFromCache));
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.list,
            'bodyMetrics',
            currentUser: user,
          );
          _markLoaded(BackupCollection.bodyMetrics, complete: false);
        },
      ),
    );

    _firestoreSubs.add(
      ownerRecords(db, 'customFoods', user.uid).snapshots().listen(
        (snap) {
          final list = snap.docs
              .map((d) => FoodItem.fromCustomFoodMap(d.id, d.data()))
              .toList();
          _savedFoods = list;
          _safeNotify();
          _markLoaded(BackupCollection.savedFoods, complete: !(snap.docs.isEmpty && snap.metadata.isFromCache));
        },
        onError: (Object err) {
          FirestoreErrorInfo.logAndFormat(
            err,
            FirestoreOperationType.list,
            'customFoods',
            currentUser: user,
          );
          _markLoaded(BackupCollection.savedFoods, complete: false);
        },
      ),
    );

    _firestoreSubs.add(
      ownerRecords(db, 'macroAlerts', user.uid).snapshots().listen(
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
    _firstSyncTimer?.cancel();
    _collectionsLoaded.clear();
    _collectionsComplete.clear();
    _firstSyncSettled = false;
  }

  /// A collection's first answer (records or an error) has arrived.
  /// It is [complete] unless it was an error, or an empty answer from this
  /// device's cache, which cannot tell "none" from "not known yet".
  void _markLoaded(String collection, {required bool complete}) {
    final hadAll = hasAllAccountRecords;
    if (complete) _collectionsComplete.add(collection);
    if (!hadAll && hasAllAccountRecords) backup.recordsLoaded();
    _collectionsLoaded.add(collection);
    if (_collectionsLoaded.containsAll(_syncedCollections)) _settleFirstSync();
  }

  void _settleFirstSync() {
    _firstSyncTimer?.cancel();
    _firstSyncSettled = true;
    unawaited(healthWrite.retryWaiting());
    _runSignInCheckIfReady();
  }

  /// Once a sign-in has completed and the first cloud sync has settled,
  /// looks for past data in the account.
  void _runSignInCheckIfReady() {
    if (_disposed || !_signInCheckPending || !_firstSyncSettled || _user == null) return;
    _signInCheckPending = false;
    unawaited(checkForPastData());
  }

  /// The check after a sign-in. An account with past data and no choice
  /// made on this device is asked what to do with it
  /// ([PastDataService.pending]). One whose choice was made is only told
  /// what it holds, then offered what its Drive backup has besides.
  Future<void> checkForPastData() async {
    final ownerId = backupOwnerId;
    final check = await pastData.checkAfterSignIn();
    if (_disposed || check != PastDataSignInCheck.alreadyChosen || backupOwnerId != ownerId) {
      return;
    }
    signInNotice.value = AccountNotice.describe(backupRecords);
    await restore.checkAfterSignIn();
  }

  void selectDate(DateTime date) {
    _selectedDate = DateTime(date.year, date.month, date.day);
    _safeNotify();
    unawaited(refreshBurned(force: true));
  }

  Future<bool> signInWithGoogle() async {
    if (!enableFirebase || _auth == null) return false;
    try {
      _syncStatus = SyncStatus.syncing;
      _popupFallbackNeeded = false;
      _safeNotify();

      final provider = FirebaseDriveAuth.provider(chooseAccount: true);
      final credential = kIsWeb
          ? await _auth!.signInWithPopup(provider)
          : await _auth!.signInWithProvider(provider);
      final signedIn = _auth!.currentUser;
      if (signedIn == null) return false;
      // The Drive token belongs to the account that just signed in. It is
      // kept in memory only.
      _switchBackupAccount(signedIn.uid);
      _driveSession.auth.acceptToken(credential.credential?.accessToken);
      backup.refreshStatus();
      _signInCheckPending = true;
      _runSignInCheckIfReady();
      return true;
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
    // First, so a backup or restore in progress writes nothing more.
    _switchBackupAccount(null);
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
    unawaited(healthWrite.mealLogged(entry));
    backup.noteChange();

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
    unawaited(healthWrite.mealDeleted(entry.id));
    unawaited(backup.noteDeleted(BackupCollection.meals, entry.id));
  }

  Future<bool> addWater(int deltaMl) async {
    final user = await _ensureAuthenticatedForWrite();
    if (enableFirebase && user == null) return false;

    final nextMl = InputSanitizer.clampInt(
      selectedDayWaterMl + deltaMl,
      0,
      20000,
    );
    await _setHydration(selectedDateKey, nextMl, user);
    unawaited(healthWrite.hydrationChanged(selectedDateKey, nextMl));
    backup.noteChange();
    return true;
  }

  /// Writes one day's water total, to the cloud or to local state.
  Future<void> _setHydration(String dateKey, int waterMl, User? user) async {
    final uid = user?.uid ?? '';
    final docId = '${uid}_$dateKey';
    final updatedAt = DateTime.now().toUtc().toIso8601String();

    if (_db != null && user != null) {
      try {
        await _db!.collection('hydrationLogs').doc(docId).set({
          'ownerId': uid,
          'dateKey': dateKey,
          'waterMl': waterMl,
          'updatedAt': updatedAt,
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
      _hydrationByDate = {..._hydrationByDate, dateKey: waterMl};
      _hydrationUpdatedAt = {..._hydrationUpdatedAt, dateKey: updatedAt};
      _safeNotify();
    }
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
      _profileSaved = true;
      _safeNotify();
    }
    backup.noteChange();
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
    backup.noteChange();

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
        : user == null && item.id.isNotEmpty
            // With cloud sync off the id follows the food's own, so saving
            // the same food again replaces it.
            ? (item.id.startsWith('${uid}_') ? item.id : '${uid}_food_${item.id}')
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
      // Kept, as in the cloud, under an id that begins with the account, so
      // that a backup of it can be restored.
      final saved = FoodItem.fromCustomFoodMap(docId, item.toCustomFoodMap(uid));
      _savedFoods = [saved, ..._savedFoods.where((f) => f.id != docId)];
      _safeNotify();
    }
    backup.noteChange();
    return true;
  }

  // Restore: each method writes one record from a backup under the id it
  // already has, so writing it twice changes nothing. They go through the
  // same sanitising and the same Firestore rules as any other write, never
  // prompt for sign-in, and throw when the record could not be written.

  /// The signed-in user for a restore write, or null when cloud sync is
  /// off. Throws if nobody is signed in.
  User? _userForRestore() {
    if (!enableFirebase) return null;
    final user = _auth?.currentUser;
    if (user == null || _db == null) throw StateError('Not signed in.');
    return user;
  }

  Future<void> _setRestoredDoc(
    String collection,
    String id,
    Map<String, dynamic> data,
    User user,
  ) async {
    try {
      await _db!.collection(collection).doc(id).set(data);
    } catch (err) {
      FirestoreErrorInfo.logAndFormat(
        err,
        FirestoreOperationType.write,
        '$collection/$id',
        currentUser: user,
      );
      rethrow;
    }
  }

  Future<void> restoreMeal(MealEntry meal) async {
    final user = _userForRestore();
    final entry = MealEntry.fromMap(
      meal.id,
      meal.toMap()..['ownerId'] = user?.uid ?? '',
    );
    if (user != null) {
      await _setRestoredDoc(BackupCollection.meals, entry.id, entry.toMap(), user);
    } else {
      _allMeals = [entry, ..._allMeals.where((m) => m.id != entry.id)]
        ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
      _safeNotify();
    }
    backup.noteChange();
  }

  Future<void> restoreHydration(HydrationRecord day) async {
    final user = _userForRestore();
    final clean = HydrationRecord.fromMap(day.toMap());
    await _setHydration(clean.dateKey, clean.waterMl, user);
    backup.noteChange();
  }

  Future<void> restoreBodyMetric(BodyMetric metric) async {
    _userForRestore();
    final saved = await saveBodyMetric(metric, adaptGoalsIfEnabled: false);
    if (!saved) throw StateError('Not signed in.');
  }

  Future<void> restoreProfile(UserProfile profile) async {
    _userForRestore();
    final saved = await saveProfile(profile);
    if (!saved) throw StateError('Not signed in.');
  }

  Future<void> restoreSavedFood(FoodItem food) async {
    final user = _userForRestore();
    if (user != null) {
      await _setRestoredDoc(
        BackupCollection.savedFoods,
        food.id,
        food.toCustomFoodMap(user.uid),
        user,
      );
    } else {
      final clean = FoodItem.fromCustomFoodMap(food.id, food.toCustomFoodMap(''));
      _savedFoods = [clean, ..._savedFoods.where((f) => f.id != clean.id)];
      _safeNotify();
    }
    backup.noteChange();
  }

  // Start fresh: each method removes one record of the account. Like the
  // restore writes they never prompt for sign-in and throw when the record
  // could not be removed; the Firestore rules decide whether it may be.

  Future<void> _eraseDoc(String collection, String id, User user) async {
    try {
      await _db!.collection(collection).doc(id).delete();
    } catch (err) {
      FirestoreErrorInfo.logAndFormat(
        err,
        FirestoreOperationType.delete,
        '$collection/$id',
        currentUser: user,
      );
      rethrow;
    }
  }

  /// Removes the document [id] of [collection], or, with cloud sync off,
  /// makes the change [locally].
  Future<void> _erase(String collection, String id, void Function() locally) async {
    final user = _userForRestore();
    if (user != null) return _eraseDoc(collection, id, user);
    locally();
    _safeNotify();
  }

  Future<void> eraseMeal(String id) => _erase(
        BackupCollection.meals,
        id,
        () => _allMeals = _allMeals.where((m) => m.id != id).toList(),
      );

  Future<void> eraseBodyMetric(String id) => _erase(
        BackupCollection.bodyMetrics,
        id,
        () => _bodyMetrics = _bodyMetrics.where((m) => m.id != id).toList(),
      );

  Future<void> eraseSavedFood(String id) => _erase(
        BackupCollection.savedFoods,
        id,
        () => _savedFoods = _savedFoods.where((f) => f.id != id).toList(),
      );

  Future<void> eraseAlert(String id) => _erase(
        'macroAlerts',
        id,
        () => _alerts = _alerts.where((a) => a.id != id).toList(),
      );

  /// Removes the water total of [dateKey]: every cloud document of that day.
  Future<void> eraseHydration(String dateKey) async {
    final user = _userForRestore();
    if (user != null) {
      for (final id in _hydrationDocIds[dateKey] ?? const <String>[]) {
        await _eraseDoc(BackupCollection.hydration, id, user);
      }
      return;
    }
    _hydrationByDate = {..._hydrationByDate}..remove(dateKey);
    _hydrationUpdatedAt = {..._hydrationUpdatedAt}..remove(dateKey);
    _safeNotify();
  }

  /// Sets the profile and goals back to the defaults.
  Future<void> resetProfile() async {
    final user = _userForRestore();
    final saved = await saveProfile(UserProfile.defaults(
      ownerId: user?.uid ?? '',
      displayName: user?.displayName ?? '',
      email: user?.email ?? '',
    ));
    if (!saved) throw StateError('Not signed in.');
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
    backup.dispose();
    restore.dispose();
    pastData.dispose();
    healthWrite.dispose();
    burned.dispose();
    signInNotice.dispose();
    foodDb.dispose();
    photoAnalyzer.dispose();
    super.dispose();
  }
}
