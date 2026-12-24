import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/nutrition_models.dart';
import '../device_settings.dart';
import 'health_record_mapper.dart';
import 'health_record_source.dart';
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
///
/// A change Health Connect does not accept is not lost. The record it was
/// about (its id only, never what it says) joins a short list kept on the
/// device for the account, and [retryWaiting] writes each listed record
/// again as it is by then: after the next write that works, when the app
/// comes back to the foreground, when the account's records have loaded and
/// when the switch is turned on. Writing a record twice changes nothing,
/// because each has a fixed client record id. With no [source] nothing can
/// be written again and the list stays empty.
///
/// Only changes made while the switch is on are written: turning it on does
/// not copy the meals logged before.
class HealthWriteService {
  HealthWriteService({
    required this.writer,
    required this.settings,
    this.source,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const String _mealPrefix = 'meal/';
  static const String _waterPrefix = 'water/';

  final HealthWriter writer;
  final DeviceSettings settings;
  final HealthRecordSource? source;
  final DateTime Function() _clock;

  final ValueNotifier<HealthWriteState> _state = ValueNotifier(HealthWriteState.off);
  final ValueNotifier<int> _waiting = ValueNotifier(0);
  bool _disposed = false;

  /// The records waiting to be written again, oldest first, for
  /// [_queueOwner].
  List<String> _queue = const [];
  String? _queueOwner;

  /// One change to the waiting list at a time.
  Future<void> _turn = Future<void>.value();

  Future<Map<String, int>>? _waterVersions;

  ValueListenable<HealthWriteState> get state => _state;

  /// How many changes of the account in use are waiting to be written.
  ValueListenable<int> get waiting => _waiting;
  bool get isSupported => writer.isSupported;
  bool get enabled => _state.value != HealthWriteState.off;

  /// Reads the saved switch. Called once when the app starts.
  Future<void> load() async {
    final saved = await settings.healthWriteEnabled();
    _set(saved && writer.isSupported ? HealthWriteState.on : HealthWriteState.off);
    unawaited(retryWaiting());
  }

  /// Turns the switch on. Asks for the write permissions first; unless they
  /// are granted the switch stays off.
  Future<HealthWriteAccess> enable() async {
    final access = await writer.requestWriteAccess();
    if (access == HealthWriteAccess.granted) {
      _set(HealthWriteState.on);
      await settings.setHealthWriteEnabled(true);
      unawaited(retryWaiting());
    }
    return access;
  }

  Future<void> disable() async {
    _set(HealthWriteState.off);
    await settings.setHealthWriteEnabled(false);
  }

  Future<void> mealLogged(MealEntry meal) =>
      _change('$_mealPrefix${meal.id}', () => _writeMeal(meal));

  /// Removing a record that was never written is not a problem, so the
  /// answer to a delete does not change the state.
  Future<void> mealDeleted(String mealId) =>
      _change('$_mealPrefix$mealId', () => _deleteMeal(mealId));

  /// The water total of [dateKey] changed to [waterMl]. A day back at zero
  /// has its record removed.
  Future<void> hydrationChanged(String dateKey, int waterMl) =>
      _change('$_waterPrefix$dateKey', () => _writeWater(dateKey, waterMl));

  /// Writes again the changes Health Connect has not accepted, oldest
  /// first, stopping at the first it still refuses. Also brings [waiting]
  /// up to date for the account in use.
  Future<void> retryWaiting() => _inTurn(() async {
        final source = this.source;
        final ownerId = source?.ownerId;
        await _loadQueue(ownerId);
        if (source == null || ownerId == null || !source.isLoaded) return;
        while (enabled && _queue.isNotEmpty) {
          final key = _queue.first;
          final accepted = await _attempt(() => _writeAgain(key, source));
          if (!enabled || source.ownerId != ownerId) return;
          if (!accepted) return _set(HealthWriteState.onWithProblem);
          _queue = _queue.sublist(1);
          await _saveQueue(ownerId);
          if (_queue.isEmpty) _set(HealthWriteState.on);
        }
      });

  /// Makes one change. When Health Connect refuses it, the record waits
  /// for [retryWaiting]; when it accepts, the record waits no longer and
  /// the others that were waiting are tried.
  Future<void> _change(String key, Future<bool> Function() write) async {
    if (!enabled) return;
    final accepted = await _attempt(write);
    if (!enabled) return;
    _set(accepted ? HealthWriteState.on : HealthWriteState.onWithProblem);
    await _inTurn(() async {
      final ownerId = source?.ownerId;
      await _loadQueue(ownerId);
      if (ownerId == null || (accepted && !_queue.contains(key))) return;
      final next = [..._queue.where((waiting) => waiting != key), if (!accepted) key];
      final over = next.length - DeviceSettings.maxHealthQueue;
      _queue = over > 0 ? next.sublist(over) : next;
      await _saveQueue(ownerId);
    });
    if (accepted) await retryWaiting();
  }

  Future<bool> _attempt(Future<bool> Function() write) async {
    try {
      return await write();
    } catch (_) {
      return false;
    }
  }

  /// Brings Health Connect in line with what the account holds now for the
  /// record [key] names.
  Future<bool> _writeAgain(String key, HealthRecordSource source) {
    if (key.startsWith(_waterPrefix)) {
      final dateKey = key.substring(_waterPrefix.length);
      return _writeWater(dateKey, source.waterMlOn(dateKey));
    }
    final mealId = key.substring(_mealPrefix.length);
    final meal = source.mealById(mealId);
    return meal == null ? _deleteMeal(mealId) : _writeMeal(meal);
  }

  Future<bool> _writeMeal(MealEntry meal) async {
    final record = HealthRecordMapper.meal(meal);
    return record == null || await writer.writeMeal(record);
  }

  Future<bool> _deleteMeal(String mealId) async {
    await writer.deleteMeal(HealthRecordMapper.mealRecordId(mealId));
    return true;
  }

  Future<bool> _writeWater(String dateKey, int waterMl) async {
    if (waterMl <= 0) {
      await writer.deleteHydration(HealthRecordMapper.hydrationRecordId(dateKey));
      return true;
    }
    final record = HealthRecordMapper.hydration(
      dateKey: dateKey,
      waterMl: waterMl,
      changedAt: _clock(),
    );
    if (record == null) return true;
    final version = await _nextWaterVersion(dateKey, record.clientRecordVersion);
    return writer.writeHydration(record.withVersion(version));
  }

  /// A version higher than the last one used for [dateKey] on this device,
  /// remembered for the next change.
  Future<int> _nextWaterVersion(String dateKey, int fromClock) async {
    final versions = await (_waterVersions ??= _readWaterVersions());
    final version = HealthRecordMapper.nextVersion(
      lastWritten: versions[dateKey],
      fromClock: fromClock,
    );
    versions[dateKey] = version;
    try {
      await settings.setWaterVersions(versions);
    } catch (_) {
      // Kept for this run of the app only.
    }
    return version;
  }

  Future<Map<String, int>> _readWaterVersions() async {
    try {
      return {...await settings.waterVersions()};
    } catch (_) {
      return {};
    }
  }

  Future<void> _loadQueue(String? ownerId) async {
    if (ownerId != _queueOwner) {
      _queue = ownerId == null ? const [] : await settings.healthQueue(ownerId);
      _queueOwner = ownerId;
    }
    _setWaiting();
  }

  Future<void> _saveQueue(String ownerId) async {
    _setWaiting();
    await settings.setHealthQueue(ownerId, _queue);
  }

  /// Runs [action] after the ones before it. A failure in device storage
  /// ends it quietly: the list is then kept for this run of the app only.
  Future<void> _inTurn(Future<void> Function() action) {
    final done = _turn.then((_) => action()).then<void>((_) {}, onError: (_) {});
    _turn = done;
    return done;
  }

  void _set(HealthWriteState state) {
    if (!_disposed) _state.value = state;
  }

  void _setWaiting() {
    if (!_disposed) _waiting.value = _queue.length;
  }

  void dispose() {
    _disposed = true;
    _state.dispose();
    _waiting.dispose();
  }
}
