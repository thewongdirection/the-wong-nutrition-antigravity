import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/health/active_energy_reader.dart';
import 'package:the_wong_nutrition/services/health/health_connect_active_energy_reader.dart';

/// Sample figures only. The channel tests stand in for the Android side of
/// the `health` plugin and check what the app asks it for.
void main() {
  group('ActiveEnergy.totalKcal', () {
    test('adds the parts', () {
      expect(ActiveEnergy.totalKcal([120, 200.5]), 320.5);
      expect(ActiveEnergy.totalKcal(const []), 0);
    });

    test('leaves out parts that are missing, negative or not a number', () {
      expect(
        ActiveEnergy.totalKcal([100, null, -50, double.nan, double.infinity, 20]),
        120,
      );
      expect(ActiveEnergy.totalKcal([double.negativeInfinity]), 0);
    });

    test('caps a day at 10,000 kcal', () {
      expect(ActiveEnergy.totalKcal([9000, 9000]), 10000);
      expect(ActiveEnergy.totalKcal([10000]), 10000);
      expect(ActiveEnergy.totalKcal([double.maxFinite, double.maxFinite]), 10000);
    });
  });

  group('HealthConnectActiveEnergyReader', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('flutter_health');
    final calls = <MethodCall>[];
    Object? answer;

    setUp(() {
      calls.clear();
      answer = const <Object?>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (answer is Exception) throw answer! as Exception;
        return answer;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final start = DateTime(2026, 12, 24);
    final end = DateTime(2026, 12, 25);

    Map<String, Object?> bucket(Object? value, {String sources = 'com.sample.watch'}) => {
          'value': value,
          'date_from': start.millisecondsSinceEpoch,
          'date_to': end.millisecondsSinceEpoch,
          'source_name': sources,
          'source_id': '',
          'is_manual_entry': false,
        };

    test('asks Health Connect for one aggregate of active energy over the range', () async {
      answer = [bucket(320.0, sources: 'com.sample.watch, com.sample.phone')];
      final reader = HealthConnectActiveEnergyReader(supportedOverride: true);
      expect(await reader.readKcal(start, end), 320);

      final call = calls.single;
      // The interval read is the plugin's Health Connect aggregate; the raw
      // record read ('getData') is never used, so overlapping records from
      // two apps are not added up here.
      expect(call.method, 'getIntervalData');
      final args = call.arguments as Map;
      expect(args['dataTypeKey'], 'ACTIVE_ENERGY_BURNED');
      expect(args['startTime'], start.millisecondsSinceEpoch);
      expect(args['endTime'], end.millisecondsSinceEpoch);
      // One interval as long as the whole range.
      expect(args['interval'], end.difference(start).inSeconds);
    });

    test('never reads basal or total energy', () async {
      final reader = HealthConnectActiveEnergyReader(supportedOverride: true);
      await reader.readKcal(start, end);
      expect(
        calls.map((c) => (c.arguments as Map)['dataTypeKey']),
        everyElement('ACTIVE_ENERGY_BURNED'),
      );
    });

    test('a day with no activity is zero, not a failure', () async {
      final reader = HealthConnectActiveEnergyReader(supportedOverride: true);
      expect(await reader.readKcal(start, end), 0);
    });

    test('an absurd aggregate is capped', () async {
      answer = [bucket(250000.0)];
      final reader = HealthConnectActiveEnergyReader(supportedOverride: true);
      expect(await reader.readKcal(start, end), ActiveEnergy.maxDailyKcal);
    });

    test('an empty range is zero without a read', () async {
      final reader = HealthConnectActiveEnergyReader(supportedOverride: true);
      expect(await reader.readKcal(start, start), 0);
      expect(await reader.readKcal(end, start), 0);
      expect(calls, isEmpty);
    });

    test('a plugin error is a quiet null', () async {
      answer = PlatformException(code: 'PERMISSION_DENIED');
      final reader = HealthConnectActiveEnergyReader(supportedOverride: true);
      expect(await reader.readKcal(start, end), isNull);
    });

    test('where there is no Health Connect nothing is sent to the plugin', () async {
      final reader = HealthConnectActiveEnergyReader(supportedOverride: false);
      expect(reader.isSupported, isFalse);
      expect(await reader.checkAccess(), ActiveEnergyAccess.unsupported);
      expect(await reader.requestAccess(), ActiveEnergyAccess.unsupported);
      expect(await reader.readKcal(start, end), isNull);
      expect(calls, isEmpty);
    });

    test('checking access never opens the permission screen', () async {
      final reader = HealthConnectActiveEnergyReader(supportedOverride: true);
      await reader.checkAccess();
      expect(calls.map((c) => c.method), isNot(contains('requestAuthorization')));
    });
  });
}
