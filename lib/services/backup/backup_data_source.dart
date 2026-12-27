import '../../models/nutrition_models.dart';
import 'backup_snapshot.dart';

/// The records an account holds right now.
class AccountRecords {
  const AccountRecords({
    this.profile,
    this.meals = const [],
    this.hydration = const [],
    this.bodyMetrics = const [],
    this.savedFoods = const [],
  });

  /// Null when no profile has been saved for the account yet.
  final UserProfile? profile;
  final List<MealEntry> meals;
  final List<HydrationRecord> hydration;
  final List<BodyMetric> bodyMetrics;
  final List<FoodItem> savedFoods;
}

/// What backup and restore need from the app's data store.
///
/// The restore methods write through the store's normal paths, so the
/// documented bounds and the Firestore rules apply to restored records. They
/// keep each record's own id, so writing one twice changes nothing, and they
/// throw when a write fails.
abstract class BackupDataSource {
  /// The signed-in account's id, or null when nobody is signed in.
  String? get ownerId;

  AccountRecords get records;

  /// Whether [records] is everything the account holds. False while the
  /// first cloud sync is under way, or when part of it failed: a backup made
  /// then would replace a full one with less.
  bool get hasAllRecords;

  Future<void> restoreProfile(UserProfile profile);
  Future<void> restoreMeal(MealEntry meal);
  Future<void> restoreHydration(HydrationRecord day);
  Future<void> restoreBodyMetric(BodyMetric metric);
  Future<void> restoreSavedFood(FoodItem food);
}
