import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/health/health_record_mapper.dart';
import 'package:the_wong_nutrition/services/health/health_write_service.dart';
import 'package:the_wong_nutrition/services/health/health_writer.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import '../regression/support.dart';

/// A health store that keeps records by client record id, as Health Connect
/// does: the same id with a higher version replaces, anything else is ignored.
class FakeHealthWriter implements HealthWriter {
  FakeHealthWriter({this.supported = true, this.access = HealthWriteAccess.granted});

  final bool supported;
  HealthWriteAccess access;
  bool acceptWrites = true;
  bool throwOnWrite = false;
  int accessRequests = 0;

  final Map<String, MealHealthRecord> meals = {};
  final Map<String, HydrationHealthRecord> water = {};
  final List<String> calls = [];

  @override
  bool get isSupported => supported;

  @override
  Future<HealthWriteAccess> requestWriteAccess() async {
    accessRequests++;
    return supported ? access : HealthWriteAccess.unsupported;
  }

  bool _begin(String call) {
    calls.add(call);
    if (throwOnWrite) throw StateError('health store crashed');
    return acceptWrites;
  }

  @override
  Future<bool> writeMeal(MealHealthRecord record) async {
    if (!_begin('writeMeal ${record.clientRecordId}')) return false;
    final existing = meals[record.clientRecordId];
    if (existing == null || record.clientRecordVersion > existing.clientRecordVersion) {
      meals[record.clientRecordId] = record;
    }
    return true;
  }

  @override
  Future<bool> deleteMeal(String clientRecordId) async {
    if (!_begin('deleteMeal $clientRecordId')) return false;
    return meals.remove(clientRecordId) != null;
  }

  @override
  Future<bool> writeHydration(HydrationHealthRecord record) async {
    if (!_begin('writeHydration ${record.clientRecordId}')) return false;
    final existing = water[record.clientRecordId];
    if (existing == null || record.clientRecordVersion > existing.clientRecordVersion) {
      water[record.clientRecordId] = record;
    }
    return true;
  }

  @override
  Future<bool> deleteHydration(String clientRecordId) async {
    if (!_begin('deleteHydration $clientRecordId')) return false;
    return water.remove(clientRecordId) != null;
  }
}

MealEntry _meal(String suffix) => MealEntry(
  id: 'uid_meal_$suffix',
  ownerId: 'uid',
  dateKey: '2026-12-24',
  mealType: MealType.lunch,
  foodName: 'Chicken Rice',
  source: FoodSource.sgFoodId,
  servingLabel: '1 plate',
  servings: 1,
  calories: 600,
  proteinG: 25,
  carbsG: 70,
  fatG: 20,
  loggedAt: DateTime(2026, 12, 24, 12, 30).toUtc().toIso8601String(),
);

({HealthWriteService service, FakeHealthWriter writer, MemorySettingsStore store}) _rig({
  bool supported = true,
  HealthWriteAccess access = HealthWriteAccess.granted,
  Map<String, String>? saved,
}) {
  final writer = FakeHealthWriter(supported: supported, access: access);
  final store = MemorySettingsStore(saved);
  var tick = 0;
  final service = HealthWriteService(
    writer: writer,
    settings: DeviceSettings(store),
    clock: () => DateTime(2026, 12, 24, 13).add(Duration(seconds: tick++)),
  );
  return (service: service, writer: writer, store: store);
}

void main() {
  group('the switch', () {
    test('is off by default and nothing is written while it is off', () async {
      final rig = _rig();
      await rig.service.load();
      expect(rig.service.enabled, isFalse);
      await rig.service.mealLogged(_meal('1'));
      await rig.service.hydrationChanged('2026-12-24', 500);
      await rig.service.mealDeleted('uid_meal_1');
      expect(rig.writer.calls, isEmpty);
      expect(rig.writer.accessRequests, 0, reason: 'nothing asks for permission by itself');
    });

    test('turning it on asks for permission and is remembered', () async {
      final rig = _rig();
      expect(await rig.service.enable(), HealthWriteAccess.granted);
      expect(rig.service.state.value, HealthWriteState.on);
      expect(rig.store.values[DeviceSettings.healthWriteKey], 'true');
    });

    for (final access in [
      HealthWriteAccess.denied,
      HealthWriteAccess.unavailable,
      HealthWriteAccess.unsupported,
    ]) {
      test('it stays off when permission ends as ${access.name}', () async {
        final rig = _rig(access: access);
        expect(await rig.service.enable(), access);
        expect(rig.service.enabled, isFalse);
        expect(rig.store.values[DeviceSettings.healthWriteKey], isNull);
      });
    }

    test('turning it off stops writing and is remembered', () async {
      final rig = _rig();
      await rig.service.enable();
      await rig.service.disable();
      await rig.service.mealLogged(_meal('1'));
      expect(rig.writer.calls, isEmpty);
      expect(rig.store.values[DeviceSettings.healthWriteKey], 'false');
    });

    test('a saved "on" is ignored where there is no Health Connect', () async {
      final rig = _rig(supported: false, saved: {DeviceSettings.healthWriteKey: 'true'});
      await rig.service.load();
      expect(rig.service.enabled, isFalse);
      expect(rig.service.isSupported, isFalse);
    });

    test('a saved "on" is restored on Android', () async {
      final rig = _rig(saved: {DeviceSettings.healthWriteKey: 'true'});
      await rig.service.load();
      expect(rig.service.enabled, isTrue);
    });
  });

  group('writing', () {
    test('a logged meal becomes one nutrition record', () async {
      final rig = _rig();
      await rig.service.enable();
      await rig.service.mealLogged(_meal('1'));
      final record = rig.writer.meals['twn_meal_1']!;
      expect(record.name, 'Chicken Rice');
      expect(record.caloriesKcal, 600);
      expect(record.mealType, MealType.lunch);
    });

    test('writing the same meal again never adds a second record', () async {
      final rig = _rig();
      await rig.service.enable();
      for (var i = 0; i < 3; i++) {
        await rig.service.mealLogged(_meal('1'));
      }
      expect(rig.writer.meals, hasLength(1));
    });

    test('deleting a meal removes its record', () async {
      final rig = _rig();
      await rig.service.enable();
      await rig.service.mealLogged(_meal('1'));
      await rig.service.mealDeleted('uid_meal_1');
      expect(rig.writer.meals, isEmpty);
    });

    test('deleting a meal that was never written is not a problem', () async {
      final rig = _rig();
      await rig.service.enable();
      await rig.service.mealDeleted('uid_meal_never');
      expect(rig.service.state.value, HealthWriteState.on);
    });

    test('each water change replaces the day\'s one hydration record', () async {
      final rig = _rig();
      await rig.service.enable();
      await rig.service.hydrationChanged('2026-12-24', 250);
      await rig.service.hydrationChanged('2026-12-24', 500);
      await rig.service.hydrationChanged('2026-12-24', 250);
      expect(rig.writer.water, hasLength(1));
      expect(rig.writer.water['twn_water_2026-12-24']!.litres, 0.25);
    });

    test('water back at zero removes the day\'s record', () async {
      final rig = _rig();
      await rig.service.enable();
      await rig.service.hydrationChanged('2026-12-24', 250);
      await rig.service.hydrationChanged('2026-12-24', 0);
      expect(rig.writer.water, isEmpty);
    });
  });

  group('failures', () {
    test('a refused write is flagged and the next good write clears the flag', () async {
      final rig = _rig();
      await rig.service.enable();
      rig.writer.acceptWrites = false;
      await rig.service.mealLogged(_meal('1'));
      expect(rig.service.state.value, HealthWriteState.onWithProblem);
      expect(rig.service.enabled, isTrue);
      rig.writer.acceptWrites = true;
      await rig.service.mealLogged(_meal('1'));
      expect(rig.service.state.value, HealthWriteState.on);
    });

    test('a crashing health store never throws into the caller', () async {
      final rig = _rig();
      await rig.service.enable();
      rig.writer.throwOnWrite = true;
      await rig.service.mealLogged(_meal('1'));
      await rig.service.hydrationChanged('2026-12-24', 250);
      await rig.service.mealDeleted('uid_meal_1');
      expect(rig.service.state.value, isNot(HealthWriteState.off));
    });
  });

  group('through the store', () {
    NutritionStore store(FakeHealthWriter writer) {
      final store = NutritionStore(
        enableFirebase: false,
        healthWriter: writer,
        settingsStore: MemorySettingsStore(),
      );
      addTearDown(store.dispose);
      return store;
    }

    test('logging, deleting and water reach Health Connect once it is on', () async {
      final writer = FakeHealthWriter();
      final s = store(writer);
      await s.healthWrite.enable();
      await s.logFood(food: sampleFood(), mealType: MealType.lunch);
      await s.addWater(250);
      await Future<void>.delayed(Duration.zero);
      expect(writer.meals, hasLength(1));
      expect(writer.water, hasLength(1));

      await s.deleteMeal(s.allMeals.single);
      await s.addWater(-250);
      await Future<void>.delayed(Duration.zero);
      expect(writer.meals, isEmpty);
      expect(writer.water, isEmpty);
    });

    test('a failing health store does not stop a meal being logged', () async {
      final writer = FakeHealthWriter()..throwOnWrite = true;
      final s = store(writer);
      await s.healthWrite.enable();
      await s.logFood(food: sampleFood(), mealType: MealType.lunch);
      expect(await s.addWater(250), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(s.allMeals, hasLength(1));
      expect(s.selectedDayWaterMl, 250);
    });

    test('with the switch off the store writes nothing to Health Connect', () async {
      final writer = FakeHealthWriter();
      final s = store(writer);
      await s.logFood(food: sampleFood(), mealType: MealType.lunch);
      await s.addWater(250);
      await Future<void>.delayed(Duration.zero);
      expect(writer.calls, isEmpty);
    });
  });
}
