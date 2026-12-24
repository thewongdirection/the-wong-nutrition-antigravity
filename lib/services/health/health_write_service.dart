import 'package:flutter/foundation.dart';

import '../../models/nutrition_models.dart';
import '../device_settings.dart';
import 'health_record_mapper.dart';
import 'health_writer.dart';

enum HealthWriteState {
  /// The switch is off, or this is not an Android device.
  off,
  on,

  /// On, but Health Connect did not accept the last write.
  onWithProblem,
}

/// Copies each logged meal and each water change to Health Connect while
/// the Profile switch is on. Nothing here can fail or delay logging a meal:
/// every call returns normally whatever Health Connect does.
class HealthWriteService {
  HealthWriteService({
    required this.writer,
    required this.settings,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final HealthWriter writer;
  final DeviceSettings settings;
  final DateTime Function() _clock;

  final ValueNotifier<HealthWriteState> _state = ValueNotifier(HealthWriteState.off);
  bool _disposed = false;

  ValueListenable<HealthWriteState> get state => _state;
  bool get isSupported => writer.isSupported;
  bool get enabled => _state.value != HealthWriteState.off;

  /// Reads the saved switch. Called once when the app starts.
  Future<void> load() async {
    final saved = await settings.healthWriteEnabled();
    _set(saved && writer.isSupported ? HealthWriteState.on : HealthWriteState.off);
  }

  /// Turns the switch on. Asks for the write permissions first; unless they
  /// are granted the switch stays off.
  Future<HealthWriteAccess> enable() async {
    final access = await writer.requestWriteAccess();
    if (access == HealthWriteAccess.granted) {
      _set(HealthWriteState.on);
      await settings.setHealthWriteEnabled(true);
    }
    return access;
  }

  Future<void> disable() async {
    _set(HealthWriteState.off);
    await settings.setHealthWriteEnabled(false);
  }

  Future<void> mealLogged(MealEntry meal) => _write(() async {
        final record = HealthRecordMapper.meal(meal);
        return record == null || await writer.writeMeal(record);
      });

  /// Removing a record that was never written is not a problem, so the
  /// answer to a delete does not change the state.
  Future<void> mealDeleted(String mealId) => _write(() async {
        await writer.deleteMeal(HealthRecordMapper.mealRecordId(mealId));
        return true;
      });

  /// The water total of [dateKey] changed to [waterMl]. A day back at zero
  /// has its record removed.
  Future<void> hydrationChanged(String dateKey, int waterMl) => _write(() async {
        if (waterMl <= 0) {
          await writer.deleteHydration(HealthRecordMapper.hydrationRecordId(dateKey));
          return true;
        }
        final record = HealthRecordMapper.hydration(
          dateKey: dateKey,
          waterMl: waterMl,
          changedAt: _clock(),
        );
        return record == null || await writer.writeHydration(record);
      });

  Future<void> _write(Future<bool> Function() write) async {
    if (!enabled) return;
    bool accepted;
    try {
      accepted = await write();
    } catch (_) {
      accepted = false;
    }
    if (enabled) _set(accepted ? HealthWriteState.on : HealthWriteState.onWithProblem);
  }

  void _set(HealthWriteState state) {
    if (!_disposed) _state.value = state;
  }

  void dispose() {
    _disposed = true;
    _state.dispose();
  }
}
