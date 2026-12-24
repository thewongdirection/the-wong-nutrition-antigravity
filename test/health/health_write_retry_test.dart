// A change Health Connect refuses waits on the device and is written once
// it accepts again; a day's water always gets a higher version. Sample
// data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/health/health_record_mapper.dart';
import 'package:the_wong_nutrition/services/health/health_record_source.dart';
import 'package:the_wong_nutrition/services/health/health_write_service.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/google_health_backup_card.dart';

import '../acceptance/support.dart';
import '../regression/support.dart' as app;

/// An account's meals and water, as the app's store would answer.
class _Records implements HealthRecordSource {
  @override
  String? ownerId = sampleOwner;

  @override
  bool isLoaded = true;

  final Map<String, MealEntry> meals = {};
  final Map<String, int> water = {};

  @override
  MealEntry? mealById(String id) => meals[id];

  @override
  int waterMlOn(String dateKey) => water[dateKey] ?? 0;
}

class _Rig {
  _Rig({MemorySettingsStore? store, RecordingHealthWriter? writer})
      : store = store ?? MemorySettingsStore(),
        writer = writer ?? RecordingHealthWriter() {
    settings = DeviceSettings(this.store);
    service = HealthWriteService(
      writer: this.writer,
      settings: settings,
      source: records,
      clock: () => now,
    );
  }

  final MemorySettingsStore store;
  final RecordingHealthWriter writer;
  final _Records records = _Records();
  late final DeviceSettings settings;
  late final HealthWriteService service;
  DateTime now = DateTime(2026, 12, 24, 14, 5);

  Future<void> log(String suffix) {
    final meal = sampleMeal(suffix);
    records.meals[meal.id] = meal;
    return service.mealLogged(meal);
  }

  Future<void> delete(String suffix) {
    final id = 'owner1_meal_$suffix';
    records.meals.remove(id);
    return service.mealDeleted(id);
  }

  Future<void> drink(String day, int totalMl) {
    records.water[day] = totalMl;
    return service.hydrationChanged(day, totalMl);
  }
}

void main() {
  group('HealthRecordMapper.nextVersion', () {
    test('is the clock when nothing was written or the clock has moved on', () {
      expect(HealthRecordMapper.nextVersion(lastWritten: null, fromClock: 1000), 1000);
      expect(HealthRecordMapper.nextVersion(lastWritten: 999, fromClock: 1000), 1000);
    });

    test('is one more than the last when the clock stood still or went back', () {
      expect(HealthRecordMapper.nextVersion(lastWritten: 1000, fromClock: 1000), 1001);
      expect(HealthRecordMapper.nextVersion(lastWritten: 5000, fromClock: 1000), 5001);
    });
  });

  group('water versions', () {
    test('are remembered on the device, so a restart with the clock set back still wins',
        () async {
      final rig = _Rig();
      await rig.service.enable();
      await rig.drink('2026-12-24', 250);
      final first = rig.writer.water.values.single.clientRecordVersion;
      expect(first, rig.now.millisecondsSinceEpoch);

      final restarted = _Rig(store: rig.store, writer: rig.writer)
        ..now = rig.now.subtract(const Duration(days: 2));
      await restarted.service.load();
      await restarted.drink('2026-12-24', 900);
      expect(rig.writer.water.values.single.litres, closeTo(0.9, 1e-9));
      expect(rig.writer.water.values.single.clientRecordVersion, first + 1);
    });

    test('each day has its own version', () async {
      final rig = _Rig();
      await rig.service.enable();
      await rig.drink('2026-12-24', 250);
      await rig.drink('2026-12-23', 250);
      final versions = await rig.settings.waterVersions();
      expect(versions.keys.toSet(), {'2026-12-23', '2026-12-24'});
      expect(versions['2026-12-23'], rig.now.millisecondsSinceEpoch);
    });

    test('a day set back to zero and filled again replaces nothing stale', () async {
      final rig = _Rig();
      await rig.service.enable();
      await rig.drink('2026-12-24', 250);
      await rig.drink('2026-12-24', 0);
      expect(rig.writer.water, isEmpty);
      await rig.drink('2026-12-24', 400);
      expect(rig.writer.water.values.single.litres, closeTo(0.4, 1e-9));
    });
  });

  group('changes Health Connect refused', () {
    test('wait on the device, are counted, and are written after the next write that works',
        () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.log('1');
      await rig.drink('2026-12-24', 500);
      expect(rig.service.state.value, HealthWriteState.onWithProblem);
      expect(rig.service.waiting.value, 2);
      expect(await rig.settings.healthQueue(sampleOwner), ['meal/owner1_meal_1', 'water/2026-12-24']);

      rig.writer.permitted = true;
      await rig.log('2');
      expect(rig.writer.meals.keys.toSet(), {'twn_meal_1', 'twn_meal_2'});
      expect(rig.writer.water.values.single.litres, closeTo(0.5, 1e-9));
      expect(rig.service.waiting.value, 0);
      expect(rig.service.state.value, HealthWriteState.on);
      expect(await rig.settings.healthQueue(sampleOwner), isEmpty);
    });

    test('hold no record contents, only which record', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.log('1');
      final saved = rig.store.values[DeviceSettings.healthQueueKey]!;
      expect(saved.contains('Chicken Rice'), isFalse);
      expect(saved.contains('500'), isFalse);
    });

    test('are written after a restart, when asked to try again', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.log('1');

      final restarted = _Rig(store: rig.store, writer: rig.writer);
      restarted.records.meals.addAll(rig.records.meals);
      rig.writer.permitted = true;
      await restarted.service.load();
      await restarted.service.retryWaiting();
      expect(rig.writer.meals.keys, ['twn_meal_1']);
      expect(restarted.service.waiting.value, 0);
    });

    test('are written when the switch is turned back on', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.log('1');
      await rig.service.disable();
      await rig.service.retryWaiting();
      expect(rig.writer.meals, isEmpty, reason: 'nothing is written while the switch is off');

      await rig.service.enable();
      await settle();
      expect(rig.writer.meals.keys, ['twn_meal_1']);
    });

    test('a record is written as it is now, once, however often it was refused', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.drink('2026-12-24', 250);
      await rig.drink('2026-12-24', 500);
      await rig.drink('2026-12-24', 750);
      expect(rig.service.waiting.value, 1);

      rig.writer.permitted = true;
      rig.writer.calls.clear();
      await rig.service.retryWaiting();
      expect(rig.writer.calls, ['writeHydration twn_water_2026-12-24']);
      expect(rig.writer.water.values.single.litres, closeTo(0.75, 1e-9));
    });

    test('a meal deleted while it waited is not written', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.log('1');
      rig.writer.permitted = true;
      await rig.delete('1');
      expect(rig.writer.meals, isEmpty);
      expect(rig.service.waiting.value, 0);
    });

    test('a delete that Health Connect threw on is done later', () async {
      final rig = _Rig();
      await rig.service.enable();
      await rig.log('1');
      rig.writer.throwOnWrite = true;
      await rig.delete('1');
      expect(rig.writer.meals.keys, ['twn_meal_1']);
      expect(rig.service.waiting.value, 1);

      rig.writer.throwOnWrite = false;
      await rig.service.retryWaiting();
      expect(rig.writer.meals, isEmpty);
      expect(rig.service.waiting.value, 0);
    });

    test('still refused: they keep waiting and nothing is lost', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.log('1');
      await rig.log('2');
      await rig.service.retryWaiting();
      await rig.service.retryWaiting();
      expect(rig.service.waiting.value, 2);
      expect(rig.service.state.value, HealthWriteState.onWithProblem);
    });

    test('nothing is written again before the account\'s records have loaded', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.log('1');
      rig.writer.permitted = true;

      final restarted = _Rig(store: rig.store, writer: rig.writer)..records.isLoaded = false;
      await restarted.service.load();
      await restarted.service.retryWaiting();
      expect(restarted.service.waiting.value, 1, reason: 'not taken for a deleted meal');
      expect(rig.writer.calls.where((c) => c.startsWith('deleteMeal')), isEmpty);

      restarted.records
        ..isLoaded = true
        ..meals.addAll(rig.records.meals);
      await restarted.service.retryWaiting();
      expect(rig.writer.meals.keys, ['twn_meal_1']);
    });

    test('belong to the account that made them', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      await rig.log('1');
      rig.writer.permitted = true;

      rig.records.ownerId = 'owner2';
      await rig.service.retryWaiting();
      expect(rig.service.waiting.value, 0);
      expect(rig.writer.meals, isEmpty);

      rig.records.ownerId = null;
      await rig.service.retryWaiting();
      expect(rig.service.waiting.value, 0);

      rig.records.ownerId = sampleOwner;
      await rig.service.retryWaiting();
      expect(rig.writer.meals.keys, ['twn_meal_1']);
    });

    test('at most ${DeviceSettings.maxHealthQueue} wait; the oldest give way', () async {
      final rig = _Rig();
      await rig.service.enable();
      rig.writer.permitted = false;
      for (var i = 0; i < DeviceSettings.maxHealthQueue + 2; i++) {
        await rig.log('$i');
      }
      expect(rig.service.waiting.value, DeviceSettings.maxHealthQueue);
      expect((await rig.settings.healthQueue(sampleOwner)).first, 'meal/owner1_meal_2');
    });

    test('device storage that fails never makes a write throw', () async {
      final store = HookedSettingsStore();
      final rig = _Rig(store: store);
      await rig.service.enable();
      store.failWrites = true;
      rig.writer.permitted = false;
      await rig.log('1');
      await rig.drink('2026-12-24', 250);
      rig.writer.permitted = true;
      await rig.drink('2026-12-24', 500);
      expect(rig.writer.water.values.single.litres, closeTo(0.5, 1e-9));
    });

    test('meals logged while the switch was off are not written when it is turned on',
        () async {
      final rig = _Rig();
      await rig.log('before');
      await rig.service.enable();
      await settle();
      await rig.log('after');
      expect(rig.writer.meals.keys, ['twn_meal_after']);
    });
  });

  testWidgets('the Profile card says how many changes are waiting', (tester) async {
    final writer = RecordingHealthWriter();
    final store = appStore(health: writer);
    await store.loadDeviceSettings();
    await store.healthWrite.enable();
    app.setWindow(tester, const Size(412, 1200));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(useGoogleFonts: false),
        home: Scaffold(
          body: SingleChildScrollView(child: GoogleHealthBackupCard(store: store)),
        ),
      ),
    );
    expect(find.text('Each meal and water change is saved to Health Connect.'), findsOneWidget);

    writer.permitted = false;
    await store.logFood(food: bowl(), mealType: MealType.lunch);
    await tester.pumpAndSettle();
    expect(
      find.text('Health Connect did not accept the last change. Check its permissions. '
          '1 change waiting to sync.'),
      findsOneWidget,
    );
    await store.addWater(250);
    await tester.pumpAndSettle();
    expect(find.textContaining('2 changes waiting to sync.'), findsOneWidget);

    writer.permitted = true;
    await store.healthWrite.retryWaiting();
    await tester.pumpAndSettle();
    expect(find.text('Each meal and water change is saved to Health Connect.'), findsOneWidget);
  });
}
