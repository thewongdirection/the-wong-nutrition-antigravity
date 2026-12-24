import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/health/health_connect_writer.dart';
import 'package:the_wong_nutrition/services/health/health_record_mapper.dart';
import 'package:the_wong_nutrition/services/health/health_writer.dart';

/// These tests stand in for the Android side of the `health` plugin and
/// check what the app sends it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_health');
  final calls = <MethodCall>[];
  Object? answer = true;

  setUp(() {
    calls.clear();
    answer = true;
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

  final meal = MealHealthRecord(
    clientRecordId: 'twn_meal_1',
    clientRecordVersion: 1,
    name: 'Chicken Rice',
    mealType: MealType.lunch,
    start: DateTime(2026, 12, 24, 12, 30),
    end: DateTime(2026, 12, 24, 12, 31),
    caloriesKcal: 600,
    proteinG: 25,
    carbsG: 70,
    fatG: 20,
  );

  test('a meal is written with its client record id and version', () async {
    final writer = HealthConnectWriter(supportedOverride: true);
    expect(await writer.writeMeal(meal), isTrue);
    final call = calls.single;
    expect(call.method, 'writeMeal');
    final args = call.arguments as Map;
    expect(args['clientRecordId'], 'twn_meal_1');
    expect(args['clientRecordVersion'], 1.0);
    expect(args['name'], 'Chicken Rice');
    expect(args['meal_type'], 'LUNCH');
    expect(args['calories'], 600);
    expect(args['protein'], 25);
    expect(args['carbs'], 70);
    expect(args['fat'], 20);
    expect(args['start_time'], meal.start.millisecondsSinceEpoch);
    expect(args['end_time'], meal.end.millisecondsSinceEpoch);
  });

  test('a meal is deleted by its client record id', () async {
    final writer = HealthConnectWriter(supportedOverride: true);
    expect(await writer.deleteMeal('twn_meal_1'), isTrue);
    final call = calls.single;
    expect(call.method, 'deleteByClientRecordId');
    expect((call.arguments as Map)['clientRecordId'], 'twn_meal_1');
    expect((call.arguments as Map)['dataTypeKey'], 'NUTRITION');
  });

  test('water is deleted by its client record id', () async {
    final writer = HealthConnectWriter(supportedOverride: true);
    await writer.deleteHydration('twn_water_2026-12-24');
    expect((calls.single.arguments as Map)['dataTypeKey'], 'WATER');
  });

  test('a refusal or a plugin error is a quiet false', () async {
    final writer = HealthConnectWriter(supportedOverride: true);
    answer = false;
    expect(await writer.writeMeal(meal), isFalse);
    answer = PlatformException(code: 'INVALID_ARGUMENT');
    expect(await writer.writeMeal(meal), isFalse);
    expect(await writer.deleteMeal('twn_meal_1'), isFalse);
  });

  test('where there is no Health Connect nothing is sent to the plugin', () async {
    final writer = HealthConnectWriter(supportedOverride: false);
    expect(writer.isSupported, isFalse);
    expect(await writer.requestWriteAccess(), HealthWriteAccess.unsupported);
    expect(await writer.writeMeal(meal), isFalse);
    expect(await writer.deleteMeal('twn_meal_1'), isFalse);
    expect(calls, isEmpty);
  });

  test('only nutrition and hydration are ever requested for writing', () {
    expect(HealthConnectWriter.writeTypes.map((t) => t.name), ['NUTRITION', 'WATER']);
  });
}
