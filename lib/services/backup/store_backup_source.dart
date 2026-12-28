import '../../models/nutrition_models.dart';
import '../nutrition_store.dart';
import 'backup_data_source.dart';
import 'backup_snapshot.dart';

/// [BackupDataSource] and [AccountEraser] over the app's [NutritionStore].
class StoreBackupSource implements BackupDataSource, AccountEraser {
  StoreBackupSource(this._store);

  final NutritionStore _store;

  @override
  String? get ownerId => _store.backupOwnerId;

  @override
  AccountRecords get records => _store.backupRecords;

  @override
  bool get hasAllRecords => _store.hasAllAccountRecords;

  @override
  Future<void> restoreProfile(UserProfile profile) => _store.restoreProfile(profile);

  @override
  Future<void> restoreMeal(MealEntry meal) => _store.restoreMeal(meal);

  @override
  Future<void> restoreHydration(HydrationRecord day) => _store.restoreHydration(day);

  @override
  Future<void> restoreBodyMetric(BodyMetric metric) => _store.restoreBodyMetric(metric);

  @override
  Future<void> restoreSavedFood(FoodItem food) => _store.restoreSavedFood(food);

  @override
  List<String> get alertIds => [for (final alert in _store.alerts) alert.id];

  @override
  Future<void> eraseAlert(String id) => _store.eraseAlert(id);

  @override
  Future<void> eraseMeal(String id) => _store.eraseMeal(id);

  @override
  Future<void> eraseHydration(String dateKey) => _store.eraseHydration(dateKey);

  @override
  Future<void> eraseBodyMetric(String id) => _store.eraseBodyMetric(id);

  @override
  Future<void> eraseSavedFood(String id) => _store.eraseSavedFood(id);

  @override
  Future<void> resetProfile() => _store.resetProfile();
}
