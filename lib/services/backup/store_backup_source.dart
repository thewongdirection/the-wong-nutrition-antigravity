import '../../models/nutrition_models.dart';
import '../nutrition_store.dart';
import 'backup_data_source.dart';
import 'backup_snapshot.dart';

/// [BackupDataSource] over the app's [NutritionStore].
class StoreBackupSource implements BackupDataSource {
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
}
