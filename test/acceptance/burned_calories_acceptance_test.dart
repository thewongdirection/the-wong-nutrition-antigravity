// Requirement D: "For the caloric count, automatically import any calories
// expended thru activities and exercises as recorded by google health".
// The arithmetic, the refresh policy with a clock the test controls, and
// the weekly sums. Sample figures only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/health/active_energy_reader.dart';
import 'package:the_wong_nutrition/services/health/burned_calories_service.dart';
import 'package:the_wong_nutrition/services/health/calorie_budget.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

class _Rig {
  _Rig({ScriptedEnergyReader? reader, MemorySettingsStore? store, DateTime? now})
      : reader = reader ?? ScriptedEnergyReader(),
        store = store ?? MemorySettingsStore(),
        now = now ?? DateTime(2026, 12, 24, 14, 5) {
    settings = DeviceSettings(this.store);
    service = BurnedCaloriesService(
      reader: this.reader,
      settings: settings,
      clock: () => this.now,
    )..addListener(() => notifications++);
    addTearDown(service.dispose);
  }

  final ScriptedEnergyReader reader;
  final MemorySettingsStore store;
  DateTime now;
  late final DeviceSettings settings;
  late final BurnedCaloriesService service;
  int notifications = 0;

  DateTime get today => DateTime(now.year, now.month, now.day);
  String get todayKey => InputSanitizer.formatDateKey(now);

  Future<void> refresh({String? owner = 'owner1', DateTime? day, bool force = false}) =>
      service.refresh(ownerId: owner, day: day ?? today, force: force);
}

CalorieBudget _budget({
  int goal = 2000,
  double eaten = 0,
  double? burned,
  bool includesActivity = false,
}) =>
    CalorieBudget.of(
      goal: goal,
      eaten: eaten,
      burned: burned,
      goalIncludesActivity: includesActivity,
    );

void main() {
  group('Left = Goal - Eaten + Burned, for a plain goal', () {
    test('the everyday case', () {
      final budget = _budget(eaten: 600, burned: 320);
      expect(budget.goal, 2000);
      expect(budget.left, 1720);
      expect(budget.exceeded, isFalse);
      expect(budget.burnedIsInformationOnly, isFalse);
    });

    test('nothing eaten, nothing burned', () {
      expect(_budget(burned: 0).left, 2000);
      expect(_budget(burned: null).left, 2000);
      expect(_budget(burned: null).burned, isNull);
      expect(_budget(burned: 0).burned, 0);
    });

    test('burned more than the goal', () {
      final budget = _budget(eaten: 500, burned: 2600);
      expect(budget.left, 4100);
      expect(budget.goal, 2000, reason: 'the goal itself is never changed');
    });

    test('eaten exactly the goal plus what was burned: nothing left, not over', () {
      final budget = _budget(eaten: 2320, burned: 320);
      expect(budget.left, 0);
      expect(budget.exceeded, isFalse);
      expect(_budget(eaten: 2320.5, burned: 320).exceeded, isTrue);
    });

    test('over the goal but inside it once burned is counted', () {
      final budget = _budget(eaten: 2200, burned: 320);
      expect(budget.exceeded, isFalse);
      expect(budget.left, 120);
    });

    test('burned that is missing, negative, not a number or infinite adds nothing', () {
      for (final burned in <double?>[null, -1, -5000, double.nan, double.infinity, double.negativeInfinity]) {
        final budget = _budget(eaten: 600, burned: burned);
        expect(budget.left, 1400, reason: '$burned');
        expect(budget.credit, 0, reason: '$burned');
        expect(budget.ratio.isFinite, isTrue, reason: '$burned');
        if (burned != null) expect(budget.burned, 0, reason: '$burned');
      }
    });

    test('a goal of zero or less falls back to a usable goal, so nothing divides by zero', () {
      for (final goal in [0, -1, -2000]) {
        final budget = _budget(goal: goal, eaten: 500, burned: 100);
        expect(budget.goal, greaterThan(0), reason: '$goal');
        expect(budget.ratio.isFinite, isTrue, reason: '$goal');
        expect(budget.left.isFinite, isTrue, reason: '$goal');
      }
    });

    test('eaten that is not a number, negative or infinite never breaks the figures', () {
      for (final eaten in [double.nan, double.infinity, double.negativeInfinity]) {
        final budget = _budget(eaten: eaten, burned: 320);
        // BUG: lib/services/health/calorie_budget.dart:23-36. `eaten` is
        // taken as given (only `burned` is checked). Expected: Left, the
        // ratio and "exceeded" stay usable numbers whatever arrives.
        // Actual: Left and the ratio become NaN or infinite, and
        // lib/widgets/calorie_figures.dart:45 (`budget.left.round()`) then
        // throws when the Today screen is built.
        expect(budget.left.isFinite, isTrue, reason: 'eaten $eaten');
        expect(budget.ratio.isFinite, isTrue, reason: 'eaten $eaten');
      }
      // Negative eaten must not hand out extra room.
      expect(_budget(eaten: -500, burned: 0).left, lessThanOrEqualTo(2000));
    });
  });

  group('Left = Goal - Eaten, when the goal already allows for activity', () {
    test('burned is shown but not added', () {
      final budget = _budget(eaten: 600, burned: 320, includesActivity: true);
      expect(budget.left, 1400);
      expect(budget.burned, 320);
      expect(budget.credit, 0);
      expect(budget.burnedIsInformationOnly, isTrue);
      expect(budget.exceeded, isFalse);
    });

    test('over the goal stays over, however much was burned', () {
      final budget = _budget(eaten: 2100, burned: 5000, includesActivity: true);
      expect(budget.exceeded, isTrue);
      expect(budget.left, -100);
    });

    test('with nothing burned there is nothing to explain', () {
      expect(_budget(burned: 0, includesActivity: true).burnedIsInformationOnly, isFalse);
      expect(_budget(burned: null, includesActivity: true).burnedIsInformationOnly, isFalse);
    });
  });

  group('the budget in the app', () {
    Future<NutritionStore> appWith(double? kcal, {required bool autoAdapt}) async {
      final store = appStore(energy: ScriptedEnergyReader(kcal: kcal));
      await store.saveProfile(UserProfile.defaults().copyWith(
        dailyCalorieGoal: 2000,
        weeklyCalorieGoal: 14000,
        healthConnectAutoAdapt: autoAdapt,
      ));
      await store.logFood(food: bowl(calories: 600), mealType: MealType.lunch);
      await store.refreshBurned(force: true);
      return store;
    }

    test('a plain goal: burned adds room', () async {
      final store = await appWith(320, autoAdapt: false);
      expect(store.selectedDayBudget.goal, 2000);
      expect(store.selectedDayBudget.eaten, 600);
      expect(store.selectedDayBudget.burned, 320);
      expect(store.selectedDayBudget.left, 1720);
    });

    test('auto-adapt on but no body measurement yet: the goal is still a plain figure',
        () async {
      final store = await appWith(320, autoAdapt: true);
      expect(store.goalIncludesActivity, isFalse);
      expect(store.selectedDayBudget.left, 1720);
    });

    test('auto-adapt on with a body measurement: burned is not counted a second time',
        () async {
      final store = await appWith(320, autoAdapt: true);
      await store.saveBodyMetric(BodyMetric(
        id: '',
        ownerId: '',
        dateKey: store.selectedDateKey,
        weightKg: 70,
        activeCaloriesKcal: 400,
        source: 'manual',
        recordedAt: DateTime.now().toUtc().toIso8601String(),
      ));
      expect(store.goalIncludesActivity, isTrue);
      final budget = store.selectedDayBudget;
      expect(budget.goal, store.profile.dailyCalorieGoal);
      expect(budget.burned, 320);
      expect(budget.left, budget.goal - 600);
      expect(budget.burnedIsInformationOnly, isTrue);
    });

    test('auto-adapt off with a body measurement: still a plain goal', () async {
      final store = await appWith(320, autoAdapt: false);
      await store.saveBodyMetric(BodyMetric(
        id: '',
        ownerId: '',
        dateKey: store.selectedDateKey,
        weightKg: 70,
        source: 'manual',
        recordedAt: DateTime.now().toUtc().toIso8601String(),
      ));
      expect(store.profile.dailyCalorieGoal, 2000);
      expect(store.selectedDayBudget.left, 1720);
    });

    test('burned is never saved as a meal, a metric or anything else in the account, and is '
        'not in a backup', () async {
      final drive = FakeDrive();
      final store = appStore(drive: drive, energy: ScriptedEnergyReader(kcal: 4321.5));
      await store.loadDeviceSettings();
      await store.logFood(food: bowl(calories: 600), mealType: MealType.lunch);
      await store.refreshBurned(force: true);
      expect(store.selectedDayBudget.burned, 4321.5);
      expect(store.allMeals, hasLength(1));
      expect(store.selectedDayTotals.calories, 600, reason: 'burned is not negative eating');
      expect(store.bodyMetrics, isEmpty);
      await store.backup.setEnabled(true);
      expect(await store.backup.backUpNow(), isTrue);
      for (final file in drive.files.values) {
        expect(file.content.contains('4321'), isFalse, reason: file.name);
        expect(file.content.toLowerCase().contains('burned'), isFalse, reason: file.name);
      }
    });

    test('the week: burned is the sum of the days that have a figure', () async {
      final reader = ScriptedEnergyReader();
      final store = appStore(energy: reader);
      await store.saveProfile(UserProfile.defaults().copyWith(
        dailyCalorieGoal: 2000,
        weeklyCalorieGoal: 14000,
        healthConnectAutoAdapt: false,
      ));
      // Last week, Monday to Sunday: all in the past, all within 30 days.
      final now = DateTime.now();
      final thisMonday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
      DateTime dayOf(int index) =>
          DateTime(thisMonday.year, thisMonday.month, thisMonday.day - 7 + index);

      // Nothing read yet: no figure at all, not a zero.
      store.selectDate(dayOf(2));
      reader.kcal = null;
      await store.refreshBurned(force: true);
      expect(store.currentWeekBudget.burned, isNull);
      expect(store.currentWeekBudget.left, 14000);

      // Monday 300, Wednesday 450.5, Sunday 0; the other days were never read.
      const figures = {0: 300.0, 2: 450.5, 6: 0.0};
      for (final entry in figures.entries) {
        reader.kcal = entry.value;
        store.selectDate(dayOf(entry.key));
        await store.refreshBurned(force: true);
      }
      for (var index = 0; index < 7; index++) {
        store.selectDate(dayOf(index));
        reader.kcal = null; // a failed read must not wipe what was read
        await store.refreshBurned(force: true);
        final week = store.currentWeekBudget;
        expect(week.burned, 750.5, reason: 'seen from day $index');
        expect(week.left, 14750.5, reason: 'seen from day $index');
        expect(week.goal, 14000);
      }

      // The week after has its own sum: nothing from last week leaks in.
      store.selectDate(thisMonday);
      reader.kcal = 120;
      await store.refreshBurned(force: true);
      expect(store.currentWeekBudget.burned, 120);
      // And the week before last has none.
      store.selectDate(DateTime(thisMonday.year, thisMonday.month, thisMonday.day - 14));
      reader.kcal = null;
      await store.refreshBurned(force: true);
      expect(store.currentWeekBudget.burned, isNull);
    });
  });

  group('the figure is kept within 0 to 10,000', () {
    test('sums', () {
      expect(ActiveEnergy.totalKcal([]), 0);
      expect(ActiveEnergy.totalKcal([null]), 0);
      expect(ActiveEnergy.totalKcal([120, 80.5]), 200.5);
      expect(ActiveEnergy.totalKcal([-50, 100]), 100);
      expect(ActiveEnergy.totalKcal([double.nan, 100, double.infinity]), 100);
      expect(ActiveEnergy.totalKcal([9999.5, 0.5]), 10000);
      expect(ActiveEnergy.totalKcal([9999, 2]), 10000);
      expect(ActiveEnergy.totalKcal([1e300, 1e300]), 10000);
      expect(ActiveEnergy.totalKcal([double.maxFinite, double.maxFinite]), 10000);
    });

    for (final (read, shown) in <(double, double)>[
      (0, 0),
      (0.4, 0.4),
      (10000, 10000),
      (10000.01, 10000),
      (25000, 10000),
      (1e18, 10000),
      (-5, 0),
      (double.nan, 0),
      (double.infinity, 0),
      (double.negativeInfinity, 0),
    ]) {
      test('a read of $read is kept as $shown', () async {
        final rig = _Rig(reader: ScriptedEnergyReader(kcal: read));
        await rig.refresh();
        expect(rig.service.kcalFor(rig.todayKey), shown);
        expect(rig.service.status, BurnedStatus.ready);
        final saved = await rig.settings.burnedByDay('owner1');
        expect(saved[rig.todayKey], shown);
      });
    }

    test('a figure tampered with in device storage is clamped when loaded', () async {
      final store = MemorySettingsStore();
      await DeviceSettings(store).setBurnedByDay('owner1', {
        '2026-12-24': 99999,
        '2026-12-23': -40,
      });
      // Health Connect cannot be reached, so nothing is read over the saved
      // figures. (With the permission refused they are dropped: see
      // "revoked later" below.)
      final rig = _Rig(
        store: store,
        reader: ScriptedEnergyReader(access: ActiveEnergyAccess.unavailable),
      );
      await rig.refresh();
      expect(rig.service.kcalFor('2026-12-24'), 10000);
      expect(rig.service.kcalFor('2026-12-23'), 0);
    });
  });

  group('when it is read', () {
    test('on opening; then not again before 15 minutes; again at exactly 15 minutes',
        () async {
      final rig = _Rig();
      await rig.refresh();
      expect(rig.reader.reads, hasLength(1));

      for (final minutes in [1, 5, 14]) {
        rig.now = DateTime(2026, 12, 24, 14, 5 + minutes);
        await rig.refresh();
        expect(rig.reader.reads, hasLength(1), reason: 'after $minutes minutes');
      }
      rig.now = DateTime(2026, 12, 24, 14, 19, 59, 999);
      await rig.refresh();
      expect(rig.reader.reads, hasLength(1), reason: '1 ms short of 15 minutes');

      rig.now = DateTime(2026, 12, 24, 14, 20);
      await rig.refresh();
      expect(rig.reader.reads, hasLength(2), reason: 'exactly 15 minutes');

      // The 15 minutes count from the last read, not from the first.
      rig.now = DateTime(2026, 12, 24, 14, 34, 59);
      await rig.refresh();
      expect(rig.reader.reads, hasLength(2));
      rig.now = DateTime(2026, 12, 24, 14, 35);
      await rig.refresh();
      expect(rig.reader.reads, hasLength(3));
    });

    test('a minute-by-minute timer for two hours reads at most every 15 minutes', () async {
      final rig = _Rig();
      final start = rig.now;
      for (var minute = 0; minute <= 120; minute++) {
        rig.now = start.add(Duration(minutes: minute));
        await rig.refresh();
      }
      expect(rig.reader.reads, hasLength(9)); // 0, 15, ... 120
    });

    test('resume, pull to refresh and a date change read at once (forced)', () async {
      final rig = _Rig();
      await rig.refresh();
      rig.now = rig.now.add(const Duration(seconds: 10));
      await rig.refresh(force: true);
      await rig.refresh(force: true);
      expect(rig.reader.reads, hasLength(3));
    });

    test('another day is read at once even when not forced, and each day keeps its figure',
        () async {
      final rig = _Rig();
      rig.reader.kcal = 300;
      await rig.refresh();
      rig.reader.kcal = 150;
      await rig.refresh(day: DateTime(2026, 12, 23));
      expect(rig.reader.reads, hasLength(2));
      expect(rig.service.kcalFor('2026-12-24'), 300);
      expect(rig.service.kcalFor('2026-12-23'), 150);
    });

    test('midnight passes while the app is open: the new day is read, the old one kept',
        () async {
      final rig = _Rig(now: DateTime(2026, 12, 31, 23, 59));
      rig.reader.kcal = 500;
      await rig.refresh();
      rig.now = DateTime(2027, 1, 1, 0, 1);
      rig.reader.kcal = 3;
      await rig.refresh();
      expect(rig.service.kcalFor('2026-12-31'), 500);
      expect(rig.service.kcalFor('2027-01-01'), 3);
      final read = rig.reader.reads.last;
      expect(read.start, DateTime(2027, 1, 1));
      expect(read.end, DateTime(2027, 1, 1, 0, 1));
    });

    test('five requests at once make one read', () async {
      final rig = _Rig()..reader.gate = Completer<void>();
      final all = [for (var i = 0; i < 5; i++) rig.refresh(force: i.isOdd)];
      await settle(5);
      expect(rig.reader.reads, hasLength(1));
      rig.reader.gate!.complete();
      await Future.wait(all);
      expect(rig.reader.reads, hasLength(1));
      expect(rig.service.kcalFor(rig.todayKey), 320);
    });

    test('requests for other days during a read: only the last one is read next', () async {
      final rig = _Rig()..reader.gate = Completer<void>();
      final first = rig.refresh();
      await settle(5);
      final others = [
        rig.refresh(day: DateTime(2026, 12, 21)),
        rig.refresh(day: DateTime(2026, 12, 22)),
        rig.refresh(day: DateTime(2026, 12, 23)),
      ];
      await settle(5);
      rig.reader.gate!.complete();
      rig.reader.gate = null;
      await Future.wait([first, ...others]);
      await settle();
      expect([for (final r in rig.reader.reads) r.start],
          [DateTime(2026, 12, 24), DateTime(2026, 12, 23)]);
    });

    test('a late workout shows at the next read; a removed one lowers the figure', () async {
      final rig = _Rig();
      rig.reader.kcal = 300;
      await rig.refresh();
      rig.reader.kcal = 760;
      await rig.refresh(force: true);
      expect(rig.service.kcalFor(rig.todayKey), 760);
      rig.reader.kcal = 410;
      await rig.refresh(force: true);
      expect(rig.service.kcalFor(rig.todayKey), 410);
      expect((await rig.settings.burnedByDay('owner1'))[rig.todayKey], 410);
    });

    test('no data is 0; a failed read keeps the earlier figure; never read is no figure',
        () async {
      final rig = _Rig();
      expect(rig.service.kcalFor(rig.todayKey), isNull);
      rig.reader.kcal = null;
      await rig.refresh();
      expect(rig.service.status, BurnedStatus.failed);
      expect(rig.service.kcalFor(rig.todayKey), isNull);

      rig.reader.kcal = 0;
      await rig.refresh(force: true);
      expect(rig.service.status, BurnedStatus.ready);
      expect(rig.service.kcalFor(rig.todayKey), 0);

      rig.reader.kcal = 250;
      await rig.refresh(force: true);
      rig.reader.kcal = null;
      await rig.refresh(force: true);
      expect(rig.service.status, BurnedStatus.failed);
      expect(rig.service.kcalFor(rig.todayKey), 250);
    });
  });

  group('the range that is read', () {
    Future<({DateTime start, DateTime end})?> rangeFor(DateTime now, DateTime day) async {
      final rig = _Rig(now: now);
      await rig.refresh(day: day);
      return rig.reader.reads.isEmpty ? null : rig.reader.reads.single;
    }

    test('today: from local midnight to now', () async {
      final range = await rangeFor(DateTime(2026, 12, 24, 14, 5), DateTime(2026, 12, 24));
      expect(range!.start, DateTime(2026, 12, 24));
      expect(range.end, DateTime(2026, 12, 24, 14, 5));
    });

    test('a past day: the whole day, midnight to midnight', () async {
      final range = await rangeFor(DateTime(2026, 12, 24, 14, 5), DateTime(2026, 12, 20, 18, 30));
      expect(range!.start, DateTime(2026, 12, 20));
      expect(range.end, DateTime(2026, 12, 21));
    });

    test('the last day of a month and of a year', () async {
      final month = await rangeFor(DateTime(2026, 5, 3, 9), DateTime(2026, 4, 30));
      expect(month!.start, DateTime(2026, 4, 30));
      expect(month.end, DateTime(2026, 5, 1));
      final year = await rangeFor(DateTime(2027, 1, 2, 9), DateTime(2026, 12, 31));
      expect(year!.start, DateTime(2026, 12, 31));
      expect(year.end, DateTime(2027, 1, 1));
    });

    test('29 Feb', () async {
      final range = await rangeFor(DateTime(2028, 3, 1, 9), DateTime(2028, 2, 29));
      expect(range!.start, DateTime(2028, 2, 29));
      expect(range.end, DateTime(2028, 3, 1));
      final onTheDay = await rangeFor(DateTime(2028, 2, 29, 23, 59, 59), DateTime(2028, 2, 29));
      expect(onTheDay!.end, DateTime(2028, 2, 29, 23, 59, 59));
    });

    test('a day that has not started, and the very first instant of today: 0, nothing read',
        () async {
      final future = _Rig();
      await future.refresh(day: DateTime(2026, 12, 25));
      expect(future.reader.reads, isEmpty);
      expect(future.service.kcalFor('2026-12-25'), 0);

      final midnight = _Rig(now: DateTime(2026, 12, 24));
      await midnight.refresh();
      expect(midnight.reader.reads, isEmpty);
      expect(midnight.service.kcalFor('2026-12-24'), 0);
    });

    test('one second after midnight reads one second', () async {
      final range = await rangeFor(DateTime(2026, 12, 24, 0, 0, 1), DateTime(2026, 12, 24));
      expect(range!.end.difference(range.start), const Duration(seconds: 1));
    });

    test('the two ends never overlap the next day, so no activity is counted in two days',
        () async {
      final rig = _Rig(now: DateTime(2026, 12, 24, 14, 5));
      for (var back = 0; back < 10; back++) {
        await rig.refresh(day: DateTime(2026, 12, 24 - back), force: true);
      }
      final ranges = rig.reader.reads.toList()..sort((a, b) => a.start.compareTo(b.start));
      for (var i = 1; i < ranges.length; i++) {
        expect(ranges[i].start, ranges[i - 1].end, reason: 'day $i starts where ${i - 1} ended');
      }
    });
  });

  group('permission', () {
    test('not allowed: "needs permission", no figure, and nothing ever asks by itself',
        () async {
      final rig = _Rig(reader: ScriptedEnergyReader(access: ActiveEnergyAccess.denied));
      for (var i = 0; i < 20; i++) {
        rig.now = rig.now.add(const Duration(minutes: 16));
        await rig.refresh(force: i.isEven);
      }
      expect(rig.service.status, BurnedStatus.needsPermission);
      expect(rig.service.kcalFor(rig.todayKey), isNull);
      expect(rig.reader.requests, 0);
      expect(rig.reader.reads, isEmpty);
    });

    test('the button asks once; allowed, the figure is read at once', () async {
      final rig = _Rig(reader: ScriptedEnergyReader(access: ActiveEnergyAccess.denied));
      await rig.refresh();
      await rig.service.requestAccess(ownerId: 'owner1', day: rig.today);
      expect(rig.reader.requests, 1);
      expect(rig.service.status, BurnedStatus.ready);
      expect(rig.service.kcalFor(rig.todayKey), 320);
    });

    test('the button asks; declined, it stays "needs permission" and does not ask again',
        () async {
      final rig = _Rig(
        reader: ScriptedEnergyReader(
          access: ActiveEnergyAccess.denied,
          accessAfterRequest: ActiveEnergyAccess.denied,
        ),
      );
      await rig.refresh();
      await rig.service.requestAccess(ownerId: 'owner1', day: rig.today);
      await rig.refresh(force: true);
      expect(rig.reader.requests, 1);
      expect(rig.service.status, BurnedStatus.needsPermission);
      expect(rig.reader.reads, isEmpty);
    });

    test('revoked later: the next read says so and does not ask', () async {
      final rig = _Rig();
      await rig.refresh();
      expect(rig.service.status, BurnedStatus.ready);
      rig.reader.access = ActiveEnergyAccess.denied;
      await rig.refresh(force: true);
      expect(rig.service.status, BurnedStatus.needsPermission);
      expect(rig.reader.requests, 0);
      expect(rig.reader.reads, hasLength(1));

      // Allowed again in system settings: it recovers without a button.
      rig.reader.access = ActiveEnergyAccess.granted;
      rig.reader.kcal = 480;
      await rig.refresh(force: true);
      expect(rig.service.status, BurnedStatus.ready);
      expect(rig.service.kcalFor(rig.todayKey), 480);
    });

    test('revoked later: the earlier figure is no longer presented as today\'s burned',
        () async {
      final rig = _Rig();
      rig.reader.kcal = 900;
      await rig.refresh();
      rig.reader.access = ActiveEnergyAccess.denied;
      rig.now = rig.now.add(const Duration(hours: 3));
      await rig.refresh(force: true);
      // BUG: lib/services/health/burned_calories_service.dart:182 returns as
      // soon as access is not granted and leaves `_kcalByDay` as it was.
      // Expected ("no permission -> not available"): with the permission
      // gone the burned figure reads as not available and adds nothing to
      // Left. Actual: the last figure read before the permission was
      // removed (900 kcal here, and the copy saved on the device after a
      // restart) keeps being shown and added to Left, next to "Allow
      // activity data", for as long as the permission stays off.
      expect(rig.service.kcalFor(rig.todayKey), isNull);
    });

    test('Health Connect missing, or not Android: said plainly, nothing read or asked',
        () async {
      final missing = _Rig(reader: ScriptedEnergyReader(access: ActiveEnergyAccess.unavailable));
      await missing.refresh();
      expect(missing.service.status, BurnedStatus.unavailable);
      final other = _Rig(reader: ScriptedEnergyReader(isSupported: false));
      await other.refresh();
      expect(other.service.status, BurnedStatus.unsupported);
      expect(other.service.isSupported, isFalse);
      for (final rig in [missing, other]) {
        expect(rig.reader.reads, isEmpty);
        expect(rig.reader.requests, 0);
        expect(rig.service.kcalFor(rig.todayKey), isNull);
      }
    });

    test('the button does nothing when nobody is signed in', () async {
      final rig = _Rig(reader: ScriptedEnergyReader(access: ActiveEnergyAccess.denied));
      await rig.service.requestAccess(ownerId: null, day: rig.today);
      expect(rig.reader.requests, 0);
    });
  });

  group('accounts', () {
    test('signed out: no figure, nothing read', () async {
      final rig = _Rig();
      await rig.refresh(owner: null);
      expect(rig.service.status, BurnedStatus.signedOut);
      expect(rig.reader.reads, isEmpty);
      expect(rig.reader.checks, 0);
    });

    test('signing out clears the figures from the screen', () async {
      final rig = _Rig();
      await rig.refresh();
      expect(rig.service.kcalFor(rig.todayKey), 320);
      await rig.refresh(owner: null);
      expect(rig.service.kcalFor(rig.todayKey), isNull);
      expect(rig.service.totalFor([rig.todayKey]), isNull);
    });

    test('the account changes during a read: that read is dropped, the new account gets '
        'its own', () async {
      final rig = _Rig()..reader.gate = Completer<void>();
      rig.reader.kcal = 500;
      final first = rig.refresh(owner: 'owner1');
      await settle(5);
      expect(rig.reader.reads, hasLength(1));

      rig.reader.kcal = 300;
      final second = rig.refresh(owner: 'owner2');
      await settle(5);
      rig.reader.gate!.complete();
      rig.reader.gate = null;
      await Future.wait([first, second]);
      await settle();

      expect(rig.service.kcalFor(rig.todayKey), 300);
      expect(rig.reader.reads, hasLength(2));
      expect(await rig.settings.burnedByDay('owner2'), {rig.todayKey: 300});
      expect(await rig.settings.burnedByDay('owner1'), isEmpty,
          reason: 'only the current account\'s figures are kept on the device');
    });

    test('sign-out during a read: the answer is thrown away', () async {
      final rig = _Rig()..reader.gate = Completer<void>();
      final first = rig.refresh(owner: 'owner1');
      await settle(5);
      final out = rig.refresh(owner: null);
      await settle(5);
      rig.reader.gate!.complete();
      await Future.wait([first, out]);
      await settle();
      expect(rig.service.kcalFor(rig.todayKey), isNull);
      expect(rig.service.status, BurnedStatus.signedOut);
      expect(rig.store.values[DeviceSettings.burnedKey], isNull);
    });

    test('the account changes while the permission is being checked', () async {
      final rig = _Rig()..reader.accessGate = Completer<void>();
      final first = rig.refresh(owner: 'owner1');
      await settle(5);
      final second = rig.refresh(owner: 'owner2');
      await settle(5);
      rig.reader.accessGate!.complete();
      rig.reader.accessGate = null;
      await Future.wait([first, second]);
      await settle();
      expect(rig.service.kcalFor(rig.todayKey), 320);
      expect(await rig.settings.burnedByDay('owner2'), {rig.todayKey: 320});
    });

    test('one account\'s saved figures are never shown to another', () async {
      final store = MemorySettingsStore();
      final first = _Rig(store: store);
      first.reader.kcal = 777;
      await first.refresh(owner: 'owner1');

      final second = _Rig(
        store: store,
        reader: ScriptedEnergyReader(access: ActiveEnergyAccess.denied),
      );
      await second.refresh(owner: 'owner2');
      expect(second.service.kcalFor(second.todayKey), isNull);
    });

    test('after a restart the same account sees its saved figure at once', () async {
      final store = MemorySettingsStore();
      final first = _Rig(store: store);
      first.reader.kcal = 640;
      await first.refresh();

      final restarted = _Rig(store: store)..reader.gate = Completer<void>();
      final reading = restarted.refresh();
      await settle(5);
      expect(restarted.service.kcalFor(restarted.todayKey), 640);
      restarted.reader.gate!.complete();
      await reading;
    });

    test('only the last 30 days are kept on the device', () async {
      final rig = _Rig(now: DateTime(2026, 3, 1, 12));
      for (var back = 0; back < 45; back++) {
        await rig.refresh(day: DateTime(2026, 3, 1 - back), force: true);
      }
      final saved = await rig.settings.burnedByDay('owner1');
      expect(saved, hasLength(30));
      expect(saved.keys.reduce((a, b) => a.compareTo(b) < 0 ? a : b), '2026-01-31');
      expect(saved.containsKey('2026-03-01'), isTrue);
    });

    test('disposed during a read: nothing is notified or thrown afterwards', () async {
      final reader = ScriptedEnergyReader()..gate = Completer<void>();
      final service = BurnedCaloriesService(
        reader: reader,
        settings: DeviceSettings(MemorySettingsStore()),
        clock: () => DateTime(2026, 12, 24, 14, 5),
      );
      final reading = service.refresh(ownerId: 'owner1', day: DateTime(2026, 12, 24));
      await settle(5);
      service.dispose();
      reader.gate!.complete();
      await expectLater(reading, completes);
    });
  });
}
