import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/health/active_energy_reader.dart';
import 'package:the_wong_nutrition/services/health/burned_calories_service.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

import 'fake_active_energy_reader.dart';

/// Sample figures only. The clock is a variable the tests move by hand.
void main() {
  late DateTime now;
  late FakeActiveEnergyReader reader;
  late MemorySettingsStore storage;
  late BurnedCaloriesService service;

  final today = DateTime(2026, 12, 24);
  const todayKey = '2026-12-24';
  final yesterday = DateTime(2026, 12, 23);
  const yesterdayKey = '2026-12-23';

  BurnedCaloriesService build() => BurnedCaloriesService(
        reader: reader,
        settings: DeviceSettings(storage),
        clock: () => now,
      );

  Future<void> refresh({DateTime? day, bool force = false, String? owner = 'u1'}) =>
      service.refresh(ownerId: owner, day: day ?? today, force: force);

  setUp(() {
    now = DateTime(2026, 12, 24, 14, 30);
    reader = FakeActiveEnergyReader();
    storage = MemorySettingsStore();
    service = build();
    addTearDown(service.dispose);
  });

  group('what is read', () {
    test('today is read from local midnight to now', () async {
      await refresh();
      expect(reader.reads.single, (start: today, end: now));
      expect(service.kcalFor(todayKey), 320);
      expect(service.status, BurnedStatus.ready);
    });

    test('an earlier day is read from midnight to midnight', () async {
      await refresh(day: yesterday);
      expect(reader.reads.single, (start: yesterday, end: today));
      expect(service.kcalFor(yesterdayKey), 320);
    });

    test('a time of day on the asked day is ignored', () async {
      await refresh(day: DateTime(2026, 12, 23, 18, 45));
      expect(reader.reads.single, (start: yesterday, end: today));
    });

    test('a day that has not started is zero without a read', () async {
      await refresh(day: DateTime(2026, 12, 25));
      expect(reader.reads, isEmpty);
      expect(service.kcalFor('2026-12-25'), 0);
    });

    test('a figure outside 0..10,000 is brought inside it', () async {
      reader.kcal = 25000;
      await refresh();
      expect(service.kcalFor(todayKey), ActiveEnergy.maxDailyKcal);
      reader.kcal = -40;
      await refresh(force: true);
      expect(service.kcalFor(todayKey), 0);
      reader.kcal = double.nan;
      await refresh(force: true);
      expect(service.kcalFor(todayKey), 0);
    });

    test('a day with no figure is not available rather than zero', () {
      expect(service.kcalFor(todayKey), isNull);
      expect(service.totalFor([todayKey, yesterdayKey]), isNull);
    });

    test('a week is the sum of the days that have a figure', () async {
      await refresh();
      reader.kcal = 180;
      await refresh(day: yesterday);
      expect(service.totalFor([yesterdayKey, todayKey, '2026-12-22']), 500);
    });
  });

  group('when it is read', () {
    test('an unforced request leaves a day read under 15 minutes ago alone', () async {
      await refresh();
      now = now.add(const Duration(minutes: 14, seconds: 59));
      await refresh();
      expect(reader.reads, hasLength(1));
      now = now.add(const Duration(seconds: 1));
      await refresh();
      expect(reader.reads, hasLength(2));
    });

    test('a forced request always reads', () async {
      await refresh();
      await refresh(force: true);
      expect(reader.reads, hasLength(2));
    });

    test('another day is read at once, even unforced', () async {
      await refresh();
      await refresh(day: yesterday);
      expect(reader.reads, hasLength(2));
    });

    test('a workout that arrives late changes the figure at the next read', () async {
      await refresh();
      reader.kcal = 540;
      now = now.add(BurnedCaloriesService.minGap);
      await refresh();
      expect(service.kcalFor(todayKey), 540);
    });

    test('a failed read also waits 15 minutes before the next unforced one', () async {
      reader.kcal = null;
      await refresh();
      await refresh();
      expect(reader.reads, hasLength(1));
    });

    test('never more than one read at a time: the same day joins the running read', () async {
      reader.gate = Completer<void>();
      final first = refresh(force: true);
      final second = refresh(force: true);
      final third = refresh();
      await pumpEventQueue();
      expect(reader.reads, hasLength(1));
      reader.gate!.complete();
      await Future.wait([first, second, third]);
      expect(reader.reads, hasLength(1));
      expect(reader.mostRunningAtOnce, 1);
    });

    test('another day asked for during a read runs after it, the latest only', () async {
      reader.gate = Completer<void>();
      final first = refresh(force: true);
      await pumpEventQueue();
      final second = refresh(day: DateTime(2026, 12, 22), force: true);
      final third = refresh(day: yesterday, force: true);
      await pumpEventQueue();
      expect(reader.reads, hasLength(1));
      reader.gate!.complete();
      await Future.wait([first, second, third]);
      expect(reader.reads.map((r) => r.start), [today, yesterday]);
      expect(reader.mostRunningAtOnce, 1);
    });

    test('listeners hear about a new figure once, and not about an unchanged one', () async {
      await refresh();
      var heard = 0;
      service.addListener(() => heard++);
      await refresh(force: true);
      expect(heard, 0);
      reader.kcal = 400;
      await refresh(force: true);
      expect(heard, 1);
    });

    test('nothing is announced within the turn that asked', () {
      var heard = 0;
      service.addListener(() => heard++);
      unawaited(refresh());
      expect(heard, 0);
    });
  });

  group('permission and availability', () {
    test('without permission nothing is read and nobody is asked', () async {
      reader.access = ActiveEnergyAccess.denied;
      await refresh();
      expect(service.status, BurnedStatus.needsPermission);
      expect(reader.reads, isEmpty);
      expect(reader.requests, 0);
      expect(service.kcalFor(todayKey), isNull);
    });

    test('allowing activity data asks once and then reads', () async {
      reader.access = ActiveEnergyAccess.denied;
      await refresh();
      await service.requestAccess(ownerId: 'u1', day: today);
      expect(reader.requests, 1);
      expect(service.status, BurnedStatus.ready);
      expect(service.kcalFor(todayKey), 320);
    });

    test('a refusal leaves the way to turn it on in place', () async {
      reader
        ..access = ActiveEnergyAccess.denied
        ..accessAfterRequest = ActiveEnergyAccess.denied;
      await service.requestAccess(ownerId: 'u1', day: today);
      expect(service.status, BurnedStatus.needsPermission);
      expect(reader.reads, isEmpty);
    });

    test('permission taken away later shows as needed again, without the last figure', () async {
      await refresh();
      reader.access = ActiveEnergyAccess.denied;
      await refresh(force: true);
      expect(service.status, BurnedStatus.needsPermission);
      expect(service.kcalFor(todayKey), isNull);

      // Nor is the figure there after a restart.
      service = build();
      addTearDown(service.dispose);
      await refresh();
      expect(service.kcalFor(todayKey), isNull);
    });

    test('not Android: not supported, nothing read', () async {
      reader.isSupported = false;
      await refresh();
      expect(service.status, BurnedStatus.unsupported);
      expect(service.isSupported, isFalse);
      expect(reader.reads, isEmpty);
    });

    test('no Health Connect on the phone', () async {
      reader.access = ActiveEnergyAccess.unavailable;
      await refresh();
      expect(service.status, BurnedStatus.unavailable);
    });

    test('a failed read keeps the last figure and says so', () async {
      await refresh();
      reader.kcal = null;
      await refresh(force: true);
      expect(service.status, BurnedStatus.failed);
      expect(service.kcalFor(todayKey), 320);
    });
  });

  group('accounts and the device', () {
    test('with no account nothing is read', () async {
      await refresh(owner: null);
      expect(service.status, BurnedStatus.signedOut);
      expect(reader.reads, isEmpty);
      await service.requestAccess(ownerId: null, day: today);
      expect(reader.requests, 0);
    });

    test('signing out clears the figures from memory', () async {
      await refresh();
      await refresh(owner: null);
      expect(service.kcalFor(todayKey), isNull);
      expect(service.status, BurnedStatus.signedOut);
    });

    test('figures are kept on the device and shown before the next read', () async {
      await refresh();
      service = build();
      addTearDown(service.dispose);
      reader.access = ActiveEnergyAccess.unavailable;
      await refresh();
      expect(service.kcalFor(todayKey), 320);
    });

    test("another account never sees the first one's figures", () async {
      await refresh();
      reader.access = ActiveEnergyAccess.denied;
      await refresh(owner: 'u2');
      expect(service.kcalFor(todayKey), isNull);
    });

    test('a read still running when the account changes is dropped and done again', () async {
      reader.gate = Completer<void>();
      final first = refresh(force: true);
      await pumpEventQueue();
      reader.kcal = 90;
      final second = refresh(owner: 'u2', force: true);
      await pumpEventQueue();
      reader.gate!.complete();
      await Future.wait([first, second]);
      expect(reader.reads, hasLength(2));
      expect(service.kcalFor(todayKey), 90);
      expect(await DeviceSettings(storage).burnedByDay('u1'), isEmpty);
    });

    test('only the last 30 days are kept', () async {
      await DeviceSettings(storage).setBurnedByDay('u1', {
        '2026-11-24': 111, // 31 days back
        '2026-11-25': 222, // 30 days back: the oldest kept
        'not-a-date': 5,
      });
      await refresh();
      expect(service.kcalFor('2026-11-24'), isNull);
      expect(service.kcalFor('2026-11-25'), 222);
      final saved = await DeviceSettings(storage).burnedByDay('u1');
      expect(saved.keys, unorderedEquals(['2026-11-25', todayKey]));
    });

    test('damaged saved figures are ignored', () async {
      await storage.write(DeviceSettings.burnedKey, '{broken');
      await refresh();
      expect(service.kcalFor(todayKey), 320);
    });

    test('nothing happens after the service is disposed', () async {
      final disposed = build()..dispose();
      await disposed.refresh(ownerId: 'u1', day: today, force: true);
      await disposed.requestAccess(ownerId: 'u1', day: today);
      expect(reader.reads, isEmpty);
      expect(reader.requests, 0);
    });
  });
}
