// Requirement A: "make sure this app can sync with google health once a
// profile login is done". The Health Connect side is a stand-in that keeps
// one record per client record id, as Health Connect does. Sample data only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/health/health_record_mapper.dart';
import 'package:the_wong_nutrition/services/health/health_write_service.dart';
import 'package:the_wong_nutrition/services/health/health_writer.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

class _Rig {
  _Rig({RecordingHealthWriter? writer, MemorySettingsStore? store})
      : writer = writer ?? RecordingHealthWriter(),
        store = store ?? MemorySettingsStore() {
    service = HealthWriteService(
      writer: this.writer,
      settings: DeviceSettings(this.store),
      clock: () => now,
    );
  }

  final RecordingHealthWriter writer;
  final MemorySettingsStore store;
  DateTime now = DateTime(2026, 12, 24, 14, 5);
  late final HealthWriteService service;

  HealthWriteState get state => service.state.value;
}

Future<NutritionStore> _appWithHealth(
  RecordingHealthWriter writer, {
  MemorySettingsStore? settings,
  bool switchOn = true,
}) async {
  final store = appStore(health: writer, settings: settings ?? MemorySettingsStore());
  await store.loadDeviceSettings();
  if (switchOn) expect(await store.healthWrite.enable(), HealthWriteAccess.granted);
  return store;
}

void main() {
  group('the switch', () {
    test('is off by default and nothing asks for permission until it is switched on',
        () async {
      final writer = RecordingHealthWriter();
      final store = await _appWithHealth(writer, switchOn: false);
      await store.logFood(food: bowl(), mealType: MealType.lunch);
      await store.addWater(250);
      await store.deleteMeal(store.allMeals.single);
      await settle();
      expect(store.healthWrite.enabled, isFalse);
      expect(writer.accessRequests, 0);
      expect(writer.calls, isEmpty);
    });

    test('switching on asks once; when allowed it stays on across a restart without asking',
        () async {
      final settings = MemorySettingsStore();
      final writer = RecordingHealthWriter();
      final first = await _appWithHealth(writer, settings: settings);
      expect(first.healthWrite.enabled, isTrue);
      expect(writer.accessRequests, 1);

      final second = await _appWithHealth(writer, settings: settings, switchOn: false);
      expect(second.healthWrite.enabled, isTrue);
      expect(writer.accessRequests, 1, reason: 'a restart never prompts');
    });

    for (final answer in [HealthWriteAccess.denied, HealthWriteAccess.unavailable]) {
      test('${answer.name}: the switch goes back off and nothing is written', () async {
        final rig = _Rig(writer: RecordingHealthWriter(access: answer));
        await rig.service.load();
        expect(await rig.service.enable(), answer);
        expect(rig.state, HealthWriteState.off);
        expect(await DeviceSettings(rig.store).healthWriteEnabled(), isFalse);
        await rig.service.mealLogged(sampleMeal('1'));
        await rig.service.hydrationChanged('2026-12-24', 500);
        expect(rig.writer.calls, isEmpty);

        // A restart must not find it on either.
        final again = _Rig(writer: rig.writer, store: rig.store);
        await again.service.load();
        expect(again.state, HealthWriteState.off);
      });
    }

    test('not Android: off, cannot be switched on, nothing is written', () async {
      final rig = _Rig(writer: RecordingHealthWriter(supported: false));
      // Even if the setting was saved on (a backup of settings from a phone).
      await DeviceSettings(rig.store).setHealthWriteEnabled(true);
      await rig.service.load();
      expect(rig.service.isSupported, isFalse);
      expect(rig.state, HealthWriteState.off);
      expect(await rig.service.enable(), HealthWriteAccess.unsupported);
      expect(rig.state, HealthWriteState.off);
      await rig.service.mealLogged(sampleMeal('1'));
      expect(rig.writer.calls, isEmpty);
    });

    test('switching off stops writing at once and is remembered', () async {
      final rig = _Rig();
      await rig.service.enable();
      await rig.service.mealLogged(sampleMeal('1'));
      await rig.service.disable();
      await rig.service.mealLogged(sampleMeal('2'));
      await rig.service.mealDeleted('owner1_meal_1');
      await rig.service.hydrationChanged('2026-12-24', 500);
      expect(rig.writer.calls, ['writeMeal twn_meal_1']);
      final again = _Rig(writer: rig.writer, store: rig.store);
      await again.service.load();
      expect(again.state, HealthWriteState.off);
    });

    test('a decline on a second try leaves an earlier "on" untouched and never loops',
        () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.access = HealthWriteAccess.denied;
      expect(await rig.service.enable(), HealthWriteAccess.denied);
      expect(rig.writer.accessRequests, 2);
    });
  });

  group('what is written', () {
    test('each logged meal, once, with its name, energy and macros', () async {
      final writer = RecordingHealthWriter();
      final store = await _appWithHealth(writer);
      await store.logFood(food: bowl(calories: 400, name: 'Sample Bowl'), mealType: MealType.lunch);
      await store.logFood(
        food: bowl(calories: 250, name: 'Sample Toast'),
        mealType: MealType.breakfast,
        servings: 2,
      );
      await settle();
      expect(writer.meals, hasLength(2));
      final byName = {for (final r in writer.meals.values) r.name: r};
      expect(byName['Sample Bowl']!.caloriesKcal, 400);
      expect(byName['Sample Bowl']!.proteinG, 20);
      expect(byName['Sample Bowl']!.carbsG, 50);
      expect(byName['Sample Bowl']!.fatG, 10);
      expect(byName['Sample Bowl']!.mealType, MealType.lunch);
      expect(byName['Sample Toast']!.caloriesKcal, 500);
      expect(byName['Sample Toast']!.mealType, MealType.breakfast);
      for (final record in writer.meals.values) {
        expect(record.end.isAfter(record.start), isTrue);
        expect(InputSanitizer.formatDateKey(record.start), store.selectedDateKey);
      }
    });

    test('every water change, as one record for the day holding the latest total', () async {
      final writer = RecordingHealthWriter();
      final store = await _appWithHealth(writer);
      for (var i = 0; i < 4; i++) {
        await store.addWater(250);
        await settle();
        await Future<void>.delayed(const Duration(milliseconds: 3));
      }
      await store.addWater(-250);
      await settle();
      expect(writer.water, hasLength(1));
      expect(writer.water.values.single.litres, closeTo(0.75, 1e-9));
      expect(writer.calls.where((c) => c.startsWith('writeHydration')), hasLength(5));
    });

    test('deleting a meal removes its record; water back to zero removes the day\'s record',
        () async {
      final writer = RecordingHealthWriter();
      final store = await _appWithHealth(writer);
      await store.logFood(food: bowl(name: 'Keep'), mealType: MealType.lunch);
      await store.logFood(food: bowl(name: 'Remove'), mealType: MealType.lunch);
      await store.addWater(250);
      await settle();
      expect(writer.meals, hasLength(2));
      expect(writer.water, hasLength(1));

      await store.deleteMeal(store.allMeals.firstWhere((m) => m.foodName == 'Remove'));
      await store.addWater(-250);
      await settle();
      expect([for (final r in writer.meals.values) r.name], ['Keep']);
      expect(writer.water, isEmpty);
    });

    test('a meal logged for another day is placed inside that day', () async {
      final writer = RecordingHealthWriter();
      final store = await _appWithHealth(writer);
      for (final day in [DateTime(2026, 12, 31), DateTime(2027, 1, 1), DateTime(2028, 2, 29)]) {
        store.selectDate(day);
        await store.logFood(food: bowl(), mealType: MealType.dinner);
        await store.addWater(250);
        await settle();
        final key = InputSanitizer.formatDateKey(day);
        final meal = writer.meals.values.last;
        expect(InputSanitizer.formatDateKey(meal.start), key);
        expect(InputSanitizer.formatDateKey(meal.end), key);
        final water = writer.water[HealthRecordMapper.hydrationRecordId(key)]!;
        expect(InputSanitizer.formatDateKey(water.start), key);
        expect(InputSanitizer.formatDateKey(water.end), key);
        expect(water.end.isAfter(water.start), isTrue);
      }
      expect(writer.meals, hasLength(3));
      expect(writer.water, hasLength(3));
    });

    test('record ids do not carry the account id', () {
      const uid = 'AbCdEf0123456789AbCdEf012345';
      final id = HealthRecordMapper.mealRecordId('${uid}_meal_1766556000000000');
      expect(id.contains(uid), isFalse);
      expect(id, 'twn_meal_1766556000000000');
      expect(HealthRecordMapper.hydrationRecordId('2026-12-24').contains(uid), isFalse);
    });

    test('different meals never share a record id; different days never share a water id',
        () {
      final ids = {
        for (var i = 0; i < 5000; i++) HealthRecordMapper.mealRecordId('uid_meal_${1766556000000000 + i}'),
      };
      expect(ids, hasLength(5000));
      final days = {
        for (var i = 0; i < 800; i++)
          HealthRecordMapper.hydrationRecordId(
            InputSanitizer.formatDateKey(DateTime.utc(2026, 1, 1 + i)),
          ),
      };
      expect(days, hasLength(800));
    });
  });

  group('retries and re-syncs never duplicate', () {
    test('the same meal written five times is one record', () async {
      final rig = _Rig();
      await rig.service.enable();
      final meal = sampleMeal('1');
      for (var i = 0; i < 5; i++) {
        await rig.service.mealLogged(meal);
      }
      expect(rig.writer.meals, hasLength(1));
    });

    test('writing a whole history again adds nothing and changes nothing', () async {
      final rig = _Rig();
      await rig.service.enable();
      final meals = manyMeals(300);
      for (final meal in meals) {
        await rig.service.mealLogged(meal);
      }
      final before = {for (final e in rig.writer.meals.entries) e.key: e.value.start};
      for (final meal in meals.reversed) {
        await rig.service.mealLogged(meal);
      }
      expect(rig.writer.meals, hasLength(300));
      expect({for (final e in rig.writer.meals.entries) e.key: e.value.start}, before);
    });

    test('a write answered twice by Health Connect (a retry after a lost answer) is one '
        'record', () async {
      final rig = _Rig();
      await rig.service.enable();
      final record = HealthRecordMapper.meal(sampleMeal('1'))!;
      await rig.writer.writeMeal(record);
      await rig.service.mealLogged(sampleMeal('1'));
      expect(rig.writer.meals, hasLength(1));
    });

    test('deleting twice, or deleting what was never written, is harmless', () async {
      final rig = _Rig();
      await rig.service.enable();
      await rig.service.mealLogged(sampleMeal('1'));
      await rig.service.mealDeleted('owner1_meal_1');
      await rig.service.mealDeleted('owner1_meal_1');
      await rig.service.mealDeleted('owner1_meal_never');
      await rig.service.hydrationChanged('2026-12-24', 0);
      expect(rig.writer.meals, isEmpty);
      expect(rig.state, HealthWriteState.on);
    });

    test('a meal deleted and logged again under a new id is one record, not two', () async {
      final rig = _Rig();
      await rig.service.enable();
      await rig.service.mealLogged(sampleMeal('1'));
      await rig.service.mealDeleted('owner1_meal_1');
      await rig.service.mealLogged(sampleMeal('2'));
      expect(rig.writer.meals.keys, ['twn_meal_2']);
    });

    test('two water changes at the same clock reading: the later total is the one kept',
        () async {
      final rig = _Rig();
      await rig.service.enable();
      await rig.service.hydrationChanged('2026-12-24', 250);
      await rig.service.hydrationChanged('2026-12-24', 500);
      // BUG: lib/services/health/health_record_mapper.dart:108 uses the
      // clock's millisecond as the record version, and Health Connect
      // ignores a write whose version is not higher. Expected: the latest
      // total always replaces the earlier one. Actual: a second change in
      // the same millisecond (or any change made after the phone's clock
      // was set back) is ignored, so Health Connect keeps the old total
      // while the app shows the new one, with no problem reported.
      expect(rig.writer.water.values.single.litres, closeTo(0.5, 1e-9));
    });

    test('a water change made after the phone\'s clock went back still replaces the total',
        () async {
      final rig = _Rig();
      await rig.service.enable();
      await rig.service.hydrationChanged('2026-12-24', 250);
      rig.now = rig.now.subtract(const Duration(minutes: 30));
      await rig.service.hydrationChanged('2026-12-24', 750);
      // BUG: same cause as the test above (health_record_mapper.dart:108).
      expect(rig.writer.water.values.single.litres, closeTo(0.75, 1e-9));
    });

    test('a meal that could not be written is written once Health Connect works again',
        () async {
      final writer = RecordingHealthWriter();
      final store = await _appWithHealth(writer);
      writer.permitted = false;
      await store.logFood(food: bowl(name: 'Missed'), mealType: MealType.lunch);
      await settle();
      expect(store.healthWrite.state.value, HealthWriteState.onWithProblem);

      writer.permitted = true;
      await store.logFood(food: bowl(name: 'Next'), mealType: MealType.dinner);
      await settle();
      // BUG: lib/services/health/health_write_service.dart:87-96. A write
      // that Health Connect refuses is dropped; there is no list of records
      // still to write and no re-sync. Expected ("every logged meal ... is
      // written to Health Connect", "retries and re-syncs never
      // duplicate"): the missed meal reaches Health Connect once it accepts
      // writes again. Actual: it never does, and the status returns to
      // plain "on" after the next successful write.
      expect([for (final r in writer.meals.values) r.name]..sort(), ['Missed', 'Next']);
    });
  });

  group('failures never block logging', () {
    Future<void> logAll(NutritionStore store) async {
      await store.logFood(food: bowl(), mealType: MealType.lunch);
      expect(await store.addWater(250), isTrue);
      await store.deleteMeal(store.allMeals.first);
      await store.logFood(food: bowl(), mealType: MealType.dinner);
    }

    test('Health Connect throws on every call', () async {
      final writer = RecordingHealthWriter();
      final store = await _appWithHealth(writer);
      writer.throwOnWrite = true;
      await logAll(store);
      await settle();
      expect(store.allMeals, hasLength(1));
      expect(store.selectedDayWaterMl, 250);
      expect(store.healthWrite.state.value, HealthWriteState.onWithProblem);
    });

    test('Health Connect never answers', () async {
      final writer = RecordingHealthWriter()..gate = Completer<void>();
      final store = await _appWithHealth(writer);
      await logAll(store).timeout(const Duration(seconds: 5));
      expect(store.allMeals, hasLength(1));
      expect(store.selectedDayWaterMl, 250);
    });

    test('permission revoked in system settings later: logging goes on, the card says so, '
        'and nothing prompts', () async {
      final writer = RecordingHealthWriter();
      final store = await _appWithHealth(writer);
      await store.logFood(food: bowl(name: 'Before'), mealType: MealType.lunch);
      await settle();
      writer.permitted = false;
      await store.logFood(food: bowl(name: 'After'), mealType: MealType.lunch);
      await store.addWater(250);
      await settle();
      expect(store.allMeals, hasLength(2));
      expect(store.healthWrite.state.value, HealthWriteState.onWithProblem);
      expect(writer.accessRequests, 1, reason: 'only the first switch-on asked');
      expect([for (final r in writer.meals.values) r.name], ['Before']);

      // Allowed again in settings: the next write clears the warning.
      writer.permitted = true;
      await store.addWater(250);
      await settle();
      expect(store.healthWrite.state.value, HealthWriteState.on);
    });

    test('a refused delete is not reported as a problem', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.service.mealDeleted('owner1_meal_1');
      expect(rig.state, HealthWriteState.on);
    });

    test('device storage failing does not stop the switch from working', () async {
      final store = HookedSettingsStore()..failWrites = true;
      final service = HealthWriteService(
        writer: RecordingHealthWriter(),
        settings: DeviceSettings(store),
      );
      try {
        await service.enable();
      } catch (_) {
        // Production storage swallows its own errors; a throw here is the
        // stand-in's doing. What matters is the state below.
      }
      expect(service.enabled, isTrue);
    });
  });

  group('signing out or closing in the middle of a write', () {
    test('a write in flight when the account signs out finishes quietly', () async {
      final writer = RecordingHealthWriter();
      final store = await _appWithHealth(writer);
      writer.gate = Completer<void>();
      await store.logFood(food: bowl(), mealType: MealType.lunch);
      await store.addWater(250);
      await store.signOut();
      writer.gate!.complete();
      writer.gate = null;
      await settle();
      expect(store.healthWrite.state.value, isNot(HealthWriteState.onWithProblem));
      // The meal was the signed-in person's own and belongs on their phone.
      expect(writer.meals, hasLength(1));
    });

    test('a write in flight when the service is disposed does not throw', () async {
      final rig = _Rig()..writer.gate = Completer<void>();
      await rig.service.enable();
      final writes = [
        rig.service.mealLogged(sampleMeal('1')),
        rig.service.hydrationChanged('2026-12-24', 500),
        rig.service.mealDeleted('owner1_meal_0'),
      ];
      await settle(3);
      rig.service.dispose();
      rig.writer.gate!.complete();
      await expectLater(Future.wait(writes), completes);
    });

    test('switching off while a write is in flight leaves the switch off', () async {
      final rig = _Rig()..writer.gate = Completer<void>();
      await rig.service.enable();
      final write = rig.service.mealLogged(sampleMeal('1'));
      await settle(3);
      await rig.service.disable();
      rig.writer.gate!.complete();
      await write;
      expect(rig.state, HealthWriteState.off);
    });

    test('a slow "allow" answer still switches it on, as the person asked', () async {
      final writer = _SlowPermissionWriter();
      final service = HealthWriteService(
        writer: writer,
        settings: DeviceSettings(MemorySettingsStore()),
      );
      final enabling = service.enable();
      await settle(3);
      // The card is left (or the app is backgrounded) and nothing more is
      // tapped; the permission answer then arrives as "granted".
      writer.answer.complete(HealthWriteAccess.granted);
      expect(await enabling, HealthWriteAccess.granted);
      expect(service.enabled, isTrue, reason: 'the person did ask for it to be on');
    });
  });
}

class _SlowPermissionWriter extends RecordingHealthWriter {
  final Completer<HealthWriteAccess> answer = Completer<HealthWriteAccess>();

  @override
  Future<HealthWriteAccess> requestWriteAccess() {
    accessRequests++;
    return answer.future;
  }
}
