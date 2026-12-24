import 'dart:async';

import 'package:the_wong_nutrition/services/health/active_energy_reader.dart';

/// A stand-in for Health Connect's active energy, with sample figures only.
class FakeActiveEnergyReader implements ActiveEnergyReader {
  FakeActiveEnergyReader({
    this.isSupported = true,
    this.access = ActiveEnergyAccess.granted,
    this.accessAfterRequest = ActiveEnergyAccess.granted,
    this.kcal = 320,
  });

  @override
  bool isSupported;

  /// What [checkAccess] answers.
  ActiveEnergyAccess access;

  /// What the person answers when asked.
  ActiveEnergyAccess accessAfterRequest;

  /// What a read answers; null is a failed read.
  double? kcal;

  /// When set, a read waits for this to complete.
  Completer<void>? gate;

  /// The ranges read, in order.
  final List<({DateTime start, DateTime end})> reads = [];
  int requests = 0;
  int running = 0;
  int mostRunningAtOnce = 0;

  @override
  Future<ActiveEnergyAccess> checkAccess() async =>
      isSupported ? access : ActiveEnergyAccess.unsupported;

  @override
  Future<ActiveEnergyAccess> requestAccess() async {
    requests++;
    return access = accessAfterRequest;
  }

  @override
  Future<double?> readKcal(DateTime start, DateTime end) async {
    reads.add((start: start, end: end));
    running++;
    if (running > mostRunningAtOnce) mostRunningAtOnce = running;
    final answer = kcal;
    await gate?.future;
    running--;
    return answer;
  }
}
