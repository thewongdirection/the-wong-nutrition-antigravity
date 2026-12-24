import '../../models/nutrition_models.dart';

/// What writing to Health Connect again, after a refused write, needs from
/// the app's records: the record as it is now.
abstract class HealthRecordSource {
  /// The account in use, or null when nobody is signed in.
  String? get ownerId;

  /// False until the account's records have arrived, so a meal that has
  /// not been loaded yet is not mistaken for a deleted one.
  bool get isLoaded;

  /// The meal with this id, or null when the account no longer holds it.
  MealEntry? mealById(String id);

  /// The water total of [dateKey] in ml; 0 when there is none.
  int waterMlOn(String dateKey);
}
