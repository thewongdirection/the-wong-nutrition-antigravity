/// Whether the app may read active energy from the phone's health data.
enum ActiveEnergyAccess {
  granted,

  /// The person has not allowed reading active calories.
  denied,

  /// Health Connect is not installed or could not be reached.
  unavailable,

  /// Not an Android device: there is no Health Connect.
  unsupported,
}

/// Reads the energy burned by activity and exercise from the phone's health
/// data. Active energy only: never basal (resting) or total energy. Behind
/// an interface so the app and its tests never depend on the plugin.
///
/// No method throws.
abstract class ActiveEnergyReader {
  /// Whether this device has Health Connect at all (Android only for now).
  bool get isSupported;

  /// The current permission, without asking the person anything.
  Future<ActiveEnergyAccess> checkAccess();

  /// Asks the person for permission to read active calories.
  Future<ActiveEnergyAccess> requestAccess();

  /// Active kcal between [start] and [end], each activity counted once, or
  /// null when the read failed.
  Future<double?> readKcal(DateTime start, DateTime end);
}

/// Bounds for one day's active energy.
class ActiveEnergy {
  ActiveEnergy._();

  /// More than this in a day is treated as a recording error and capped.
  static const double maxDailyKcal = 10000;

  /// The sum of [parts] within 0..[maxDailyKcal]. Parts that are missing,
  /// negative or not a number are left out.
  static double totalKcal(Iterable<num?> parts) {
    var sum = 0.0;
    for (final part in parts) {
      if (part != null && part.isFinite && part > 0) sum += part;
    }
    return sum.clamp(0, maxDailyKcal).toDouble();
  }
}
