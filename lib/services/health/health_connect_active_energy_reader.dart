import 'package:flutter/foundation.dart';
import 'package:health/health.dart' as hc;

import 'active_energy_reader.dart';

/// [ActiveEnergyReader] on Android Health Connect, through the `health`
/// plugin.
///
/// The figure is Health Connect's own aggregate (`ACTIVE_CALORIES_TOTAL`,
/// read with the plugin's interval read as one interval covering the whole
/// range), not a sum of raw records. Where a watch and a phone app recorded
/// the same activity, Health Connect counts only the app that is highest in
/// the person's app priority list for the overlapping time, so nothing is
/// counted twice and no record matching is done here.
class HealthConnectActiveEnergyReader implements ActiveEnergyReader {
  HealthConnectActiveEnergyReader({hc.Health? health, this.supportedOverride})
      : _health = health ?? hc.Health();

  static const List<hc.HealthDataType> _types = [hc.HealthDataType.ACTIVE_ENERGY_BURNED];
  static const List<hc.HealthDataAccess> _read = [hc.HealthDataAccess.READ];

  final hc.Health _health;

  /// Lets a test say whether the device has Health Connect.
  final bool? supportedOverride;

  @override
  bool get isSupported =>
      supportedOverride ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<ActiveEnergyAccess> checkAccess() => _access(ask: false);

  @override
  Future<ActiveEnergyAccess> requestAccess() => _access(ask: true);

  Future<ActiveEnergyAccess> _access({required bool ask}) async {
    if (!isSupported) return ActiveEnergyAccess.unsupported;
    try {
      if (!await _health.isHealthConnectAvailable()) return ActiveEnergyAccess.unavailable;
      // The plugin's request can hang when the permission is already
      // granted, so it is checked before and after.
      if (await _hasAccess()) return ActiveEnergyAccess.granted;
      if (!ask) return ActiveEnergyAccess.denied;
      await _health.requestAuthorization(_types, permissions: _read);
      return await _hasAccess() ? ActiveEnergyAccess.granted : ActiveEnergyAccess.denied;
    } catch (_) {
      return ActiveEnergyAccess.unavailable;
    }
  }

  Future<bool> _hasAccess() async =>
      await _health.hasPermissions(_types, permissions: _read) ?? false;

  @override
  Future<double?> readKcal(DateTime start, DateTime end) async {
    if (!isSupported) return null;
    final seconds = end.difference(start).inSeconds;
    if (seconds <= 0) return 0;
    try {
      final intervals = await _health.getHealthIntervalDataFromTypes(
        startDate: start,
        endDate: end,
        types: _types,
        interval: seconds,
      );
      return ActiveEnergy.totalKcal([
        for (final interval in intervals)
          if (interval.value case final hc.NumericHealthValue value) value.numericValue,
      ]);
    } catch (_) {
      return null;
    }
  }
}
