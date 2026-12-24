import 'health_record_mapper.dart';

/// How a request for permission to write to Health Connect ended.
enum HealthWriteAccess {
  granted,

  /// The person did not allow writing nutrition and hydration.
  denied,

  /// Health Connect is not installed or could not be reached.
  unavailable,

  /// Not an Android device: there is no Health Connect.
  unsupported,
}

/// Writes the app's meals and water to the phone's health data. Behind an
/// interface so the app and its tests never depend on the plugin directly.
///
/// No method throws. A write returns whether the health store accepted it.
abstract class HealthWriter {
  /// Whether this device has Health Connect at all (Android only for now).
  bool get isSupported;

  /// Asks for permission to write nutrition and hydration.
  Future<HealthWriteAccess> requestWriteAccess();

  /// Writes or replaces one meal.
  Future<bool> writeMeal(MealHealthRecord record);

  /// Removes one meal by its client record id.
  Future<bool> deleteMeal(String clientRecordId);

  /// Writes or replaces one day's water total.
  Future<bool> writeHydration(HydrationHealthRecord record);

  /// Removes one day's water total by its client record id.
  Future<bool> deleteHydration(String clientRecordId);
}
