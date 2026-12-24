import 'package:flutter/foundation.dart';
import 'package:health/health.dart' as hc;

import '../../models/nutrition_models.dart';
import 'health_record_mapper.dart';
import 'health_writer.dart';

/// [HealthWriter] on Android Health Connect, through the `health` plugin.
///
/// Writes are idempotent by Health Connect's own client record ids: each
/// record is written with a `clientRecordId` and `clientRecordVersion`, and
/// Health Connect replaces a record that has the same id and a lower
/// version, and ignores one whose version is not higher. Deleting uses
/// `deleteByClientRecordId`, so no Health Connect record id is ever stored.
class HealthConnectWriter implements HealthWriter {
  HealthConnectWriter({hc.Health? health, this.supportedOverride})
      : _health = health ?? hc.Health();

  static const List<hc.HealthDataType> writeTypes = [
    hc.HealthDataType.NUTRITION,
    hc.HealthDataType.WATER,
  ];
  static const List<hc.HealthDataAccess> _writeAccess = [
    hc.HealthDataAccess.WRITE,
    hc.HealthDataAccess.WRITE,
  ];

  final hc.Health _health;

  /// Lets a test say whether the device has Health Connect.
  final bool? supportedOverride;

  @override
  bool get isSupported =>
      supportedOverride ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<HealthWriteAccess> requestWriteAccess() async {
    if (!isSupported) return HealthWriteAccess.unsupported;
    try {
      await _health.configure();
      if (!await _health.isHealthConnectAvailable()) return HealthWriteAccess.unavailable;
      // The plugin's request can hang when everything is already granted,
      // and answers true when only one of the two was allowed, so the
      // permissions are checked before and after.
      if (await _hasWriteAccess()) return HealthWriteAccess.granted;
      await _health.requestAuthorization(writeTypes, permissions: _writeAccess);
      return await _hasWriteAccess() ? HealthWriteAccess.granted : HealthWriteAccess.denied;
    } catch (_) {
      return HealthWriteAccess.unavailable;
    }
  }

  Future<bool> _hasWriteAccess() async =>
      await _health.hasPermissions(writeTypes, permissions: _writeAccess) ?? false;

  @override
  Future<bool> writeMeal(MealHealthRecord record) => _attempt(() => _health.writeMeal(
        mealType: _mealType(record.mealType),
        startTime: record.start,
        endTime: record.end,
        clientRecordId: record.clientRecordId,
        clientRecordVersion: record.clientRecordVersion.toDouble(),
        name: record.name,
        caloriesConsumed: record.caloriesKcal,
        protein: record.proteinG,
        carbohydrates: record.carbsG,
        fatTotal: record.fatG,
        recordingMethod: hc.RecordingMethod.manual,
      ));

  @override
  Future<bool> deleteMeal(String clientRecordId) => _attempt(() => _health.deleteByClientRecordId(
        dataTypeKey: hc.HealthDataType.NUTRITION,
        clientRecordId: clientRecordId,
      ));

  @override
  Future<bool> writeHydration(HydrationHealthRecord record) =>
      _attempt(() => _health.writeHealthData(
            value: record.litres,
            unit: hc.HealthDataUnit.LITER,
            type: hc.HealthDataType.WATER,
            startTime: record.start,
            endTime: record.end,
            clientRecordId: record.clientRecordId,
            clientRecordVersion: record.clientRecordVersion.toDouble(),
            recordingMethod: hc.RecordingMethod.manual,
          ));

  @override
  Future<bool> deleteHydration(String clientRecordId) =>
      _attempt(() => _health.deleteByClientRecordId(
            dataTypeKey: hc.HealthDataType.WATER,
            clientRecordId: clientRecordId,
          ));

  Future<bool> _attempt(Future<bool> Function() write) async {
    if (!isSupported) return false;
    try {
      return await write();
    } catch (_) {
      return false;
    }
  }

  static hc.MealType _mealType(MealType type) => switch (type) {
        MealType.breakfast => hc.MealType.BREAKFAST,
        MealType.lunch => hc.MealType.LUNCH,
        MealType.dinner => hc.MealType.DINNER,
        MealType.snack => hc.MealType.SNACK,
      };
}
