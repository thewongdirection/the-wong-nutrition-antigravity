import '../../models/nutrition_models.dart';
import '../nutrition_store.dart';
import 'health_record_source.dart';

/// [HealthRecordSource] over the app's [NutritionStore].
class StoreHealthSource implements HealthRecordSource {
  StoreHealthSource(this._store);

  final NutritionStore _store;

  @override
  String? get ownerId => _store.backupOwnerId;

  @override
  bool get isLoaded => _store.accountRecordsLoaded;

  @override
  MealEntry? mealById(String id) =>
      _store.allMeals.where((meal) => meal.id == id).firstOrNull;

  @override
  int waterMlOn(String dateKey) => _store.waterMlOn(dateKey);
}
