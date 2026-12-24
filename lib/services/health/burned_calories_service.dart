import 'package:flutter/foundation.dart';

import '../../models/nutrition_models.dart';
import '../device_settings.dart';
import 'active_energy_reader.dart';

/// Why the burned figure is, or is not, there.
enum BurnedStatus {
  /// Nothing has been read yet.
  checking,

  /// No account is in use, so nothing is read.
  signedOut,

  /// Not an Android device.
  unsupported,

  /// Health Connect is not installed or could not be reached.
  unavailable,

  /// The person has not allowed reading active calories, or has taken the
  /// permission back: no figure is shown.
  needsPermission,

  /// The last read worked.
  ready,

  /// The last read failed; any earlier figure is still shown.
  failed,
}

/// Keeps the calories burned by activity, per day, as read from Health
/// Connect.
///
/// A read happens when the app asks for one: forced (the app came back to
/// the foreground, the day changed, the person pulled to refresh or gave
/// permission) or not forced (Today came into view, a timer tick), in which
/// case a day read less than [minGap] ago is left alone. Only one read runs
/// at a time: a request for the same day joins it, and a request for
/// another day runs after it, the latest one only. A workout that reaches
/// Health Connect late simply changes the figure at the next read.
///
/// The figures live in memory and, for the last [keptDays] days, in the
/// device's settings, so a day shows at once on the next start. They are
/// dropped from both as soon as a read finds the permission gone. They are
/// never sent to Firestore or put in a backup: Health Connect is their
/// source and they are read again on demand. Nothing here is logged.
class BurnedCaloriesService extends ChangeNotifier {
  BurnedCaloriesService({
    required this.reader,
    required this.settings,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// A day read more recently than this is not read again unless forced.
  static const Duration minGap = Duration(minutes: 15);

  /// How many days of figures are kept on the device.
  static const int keptDays = 30;

  final ActiveEnergyReader reader;
  final DeviceSettings settings;
  final DateTime Function() _clock;

  String? _ownerId;
  Map<String, double> _kcalByDay = {};
  BurnedStatus _status = BurnedStatus.checking;
  String? _lastReadDay;
  DateTime? _lastReadAt;

  Future<void>? _inFlight;
  String? _inFlightDay;
  int _inFlightGeneration = 0;
  DateTime? _queuedDay;

  /// Goes up when the account changes, so a read that was running for the
  /// previous account is dropped.
  int _generation = 0;
  bool _disposed = false;

  BurnedStatus get status => _status;

  /// Whether this device can have the figure at all.
  bool get isSupported => reader.isSupported;

  /// Active kcal for [dateKey], or null when it has not been read.
  double? kcalFor(String dateKey) => _kcalByDay[dateKey];

  /// Active kcal over the days of [dateKeys] that have a figure, or null
  /// when none has.
  double? totalFor(Iterable<String> dateKeys) {
    double? total;
    for (final key in dateKeys) {
      final kcal = _kcalByDay[key];
      if (kcal != null) total = (total ?? 0) + kcal;
    }
    return total;
  }

  /// Brings [day]'s figure up to date for [ownerId]. With no owner the
  /// figures are cleared and nothing is read. Never asks for permission.
  Future<void> refresh({
    required String? ownerId,
    required DateTime day,
    bool force = false,
  }) async {
    // Listeners are never told within the caller's own turn, so a screen
    // may ask for a refresh while it is being built.
    await null;
    if (_disposed) return;
    if (ownerId != _ownerId) await _switchOwner(ownerId);
    if (_disposed || ownerId != _ownerId) return;
    if (ownerId == null) return _setStatus(BurnedStatus.signedOut);

    final dateKey = InputSanitizer.formatDateKey(day);
    final running = _inFlight;
    if (running != null) {
      // A read for another day, or one started for the previous account,
      // does not answer this request: it runs next.
      if (_inFlightDay != dateKey || _inFlightGeneration != _generation) _queuedDay = day;
      return running;
    }
    if (!force && !_isDue(dateKey)) return;

    _inFlightDay = dateKey;
    _inFlightGeneration = _generation;
    final read = _read(ownerId, day, dateKey);
    _inFlight = read;
    try {
      await read;
    } finally {
      _inFlight = null;
      _inFlightDay = null;
    }
    final queued = _queuedDay;
    _queuedDay = null;
    if (queued != null) await refresh(ownerId: _ownerId, day: queued, force: true);
  }

  /// Asks the person to allow reading active calories, then reads [day].
  /// Only ever called from a button.
  Future<void> requestAccess({required String? ownerId, required DateTime day}) async {
    if (_disposed || ownerId == null) return;
    final access = await reader.requestAccess();
    if (_disposed) return;
    if (access == ActiveEnergyAccess.granted) {
      await refresh(ownerId: ownerId, day: day, force: true);
    } else {
      _setStatus(_statusFor(access));
    }
  }

  bool _isDue(String dateKey) {
    final last = _lastReadAt;
    return last == null || _lastReadDay != dateKey || _clock().difference(last) >= minGap;
  }

  Future<void> _switchOwner(String? ownerId) async {
    final generation = ++_generation;
    _ownerId = ownerId;
    _kcalByDay = {};
    _lastReadDay = null;
    _lastReadAt = null;
    _queuedDay = null;
    _setStatus(BurnedStatus.checking, always: true);
    if (ownerId == null) return;
    final saved = await settings.burnedByDay(ownerId);
    if (_disposed || generation != _generation) return;
    // A figure read while the saved ones were loading is the newer one.
    _kcalByDay = _recent({...saved, ..._kcalByDay});
    _notify();
  }

  Future<void> _read(String ownerId, DateTime day, String dateKey) async {
    final generation = _generation;
    final now = _clock();
    final start = DateTime(day.year, day.month, day.day);
    final nextMidnight = DateTime(day.year, day.month, day.day + 1);
    final end = nextMidnight.isAfter(now) ? now : nextMidnight;

    if (!reader.isSupported) return _setStatus(BurnedStatus.unsupported);
    final access = await reader.checkAccess();
    if (_disposed || generation != _generation) return;
    if (access == ActiveEnergyAccess.denied) return _forgetFigures(ownerId);
    if (access != ActiveEnergyAccess.granted) return _setStatus(_statusFor(access));

    // A day that has not started has no activity to read.
    final read = end.isAfter(start) ? await reader.readKcal(start, end) : 0.0;
    if (_disposed || generation != _generation) return;
    _lastReadDay = dateKey;
    _lastReadAt = now;
    if (read == null) return _setStatus(BurnedStatus.failed);

    final kcal = ActiveEnergy.totalKcal([read]);
    final changed = _kcalByDay[dateKey] != kcal;
    _kcalByDay = _recent({..._kcalByDay, dateKey: kcal});
    _setStatus(BurnedStatus.ready, always: changed);
    if (changed) await settings.setBurnedByDay(ownerId, _kcalByDay);
  }

  /// The person does not let the app read active calories (any more). The
  /// figures read while they did are dropped, here and on the device, so
  /// burned shows as not available and adds nothing to what is left.
  Future<void> _forgetFigures(String ownerId) async {
    final hadFigures = _kcalByDay.isNotEmpty;
    _kcalByDay = {};
    _lastReadDay = null;
    _lastReadAt = null;
    _setStatus(BurnedStatus.needsPermission, always: hadFigures);
    if (hadFigures) await settings.setBurnedByDay(ownerId, _kcalByDay);
  }

  /// [kcalByDay] without the days older than [keptDays].
  Map<String, double> _recent(Map<String, double> kcalByDay) {
    final now = _clock();
    final oldest = InputSanitizer.formatDateKey(
      DateTime(now.year, now.month, now.day - (keptDays - 1)),
    );
    return {
      for (final entry in kcalByDay.entries)
        if (entry.key.compareTo(oldest) >= 0)
          entry.key: ActiveEnergy.totalKcal([entry.value]),
    };
  }

  static BurnedStatus _statusFor(ActiveEnergyAccess access) => switch (access) {
        ActiveEnergyAccess.granted => BurnedStatus.ready,
        ActiveEnergyAccess.denied => BurnedStatus.needsPermission,
        ActiveEnergyAccess.unavailable => BurnedStatus.unavailable,
        ActiveEnergyAccess.unsupported => BurnedStatus.unsupported,
      };

  void _setStatus(BurnedStatus status, {bool always = false}) {
    if (_status == status && !always) return;
    _status = status;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
