// The store, backup and restore working together, with Google Drive faked.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_status.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import '../regression/support.dart' as app;
import 'support.dart';

NutritionStore _store(FakeDrive drive, {FakeDriveAuth? auth, LocalSettingsStore? settings}) {
  final store = NutritionStore(
    enableFirebase: false,
    driveAuth: auth ?? FakeDriveAuth(token: 'token-1'),
    driveClient: drive,
    settingsStore: settings ?? MemorySettingsStore(),
  );
  addTearDown(store.dispose);
  return store;
}

Future<void> _fill(NutritionStore store) async {
  await store.saveProfile(store.profile.copyWith(dailyCalorieGoal: 2450));
  await store.logFood(food: app.sampleFood(), mealType: MealType.lunch);
  await store.logFood(food: app.sampleFood(), mealType: MealType.dinner);
  await store.addWater(750);
  await store.saveBodyMetric(
    BodyMetric(
      id: '',
      ownerId: '',
      dateKey: store.selectedDateKey,
      weightKg: 71.5,
      source: 'manual',
      recordedAt: DateTime.now().toUtc().toIso8601String(),
    ),
    adaptGoalsIfEnabled: false,
  );
}

void main() {
  test('with cloud sync off and no Google sign-in, backup is a clear no-op', () async {
    final store = NutritionStore(enableFirebase: false, settingsStore: MemorySettingsStore());
    addTearDown(store.dispose);
    await store.loadDeviceSettings();
    expect(store.backup.status.value.phase, BackupPhase.unavailable);
    await store.backup.setEnabled(true);
    await store.logFood(food: app.sampleFood(), mealType: MealType.lunch);
    expect(await store.backup.backUpNow(), isFalse);
    expect((await store.restore.findOffer()).kind, RestoreOfferKind.unavailable);
    expect(store.allMeals, hasLength(1));
  });

  test('everything recorded is in the backup, and never the Gemini key', () async {
    final drive = FakeDrive();
    final store = _store(drive);
    await store.photoAnalyzer.saveUserGeminiApiKey('AIzaFAKEFAKEFAKE1234567890');
    await _fill(store);
    await store.backup.setEnabled(true);
    expect(await store.backup.backUpNow(), isTrue);

    final content = drive.contentOf('nutrition-backup.json')!;
    final snapshot = BackupCodec.decode(content).snapshot!;
    expect(snapshot.meals, hasLength(2));
    expect(snapshot.hydration.single.waterMl, 750);
    expect(snapshot.bodyMetrics.single.weightKg, 71.5);
    expect(snapshot.profile!.dailyCalorieGoal, 2450);
    expect(content, isNot(contains('AIzaFAKEFAKEFAKE1234567890')));
    expect(content, isNot(contains('token-1')));
  });

  test('a fresh install restores what the backup holds, once', () async {
    final drive = FakeDrive();
    final first = _store(drive);
    await _fill(first);
    await first.backup.setEnabled(true);
    await first.backup.backUpNow();

    final second = _store(drive);
    final offer = await second.restore.findOffer();
    expect(offer.kind, RestoreOfferKind.available);
    expect(offer.plan!.meals, hasLength(2));

    final outcome = await second.restore.restore(offer);
    expect(outcome.end, RestoreEnd.completed);
    expect(second.allMeals.map((m) => m.id), unorderedEquals(first.allMeals.map((m) => m.id)));
    expect(second.selectedDayWaterMl, 750);
    expect(second.bodyMetrics.single.weightKg, 71.5);
    expect(second.profile.dailyCalorieGoal, 2450);

    // Asking again finds nothing left to do, and restoring again adds nothing.
    expect((await second.restore.findOffer()).kind, RestoreOfferKind.upToDate);
    await second.restore.restore(offer);
    expect(second.allMeals, hasLength(2));
    expect(second.bodyMetrics, hasLength(1));
  });

  test('a meal deleted in the app is not offered back by an older backup', () async {
    final drive = FakeDrive();
    final settings = MemorySettingsStore();
    final store = _store(drive, settings: settings);
    await _fill(store);
    await store.backup.setEnabled(true);
    await store.backup.backUpNow();
    await store.backup.setEnabled(false);

    final removed = store.allMeals.first;
    await store.deleteMeal(removed);
    await Future<void>.delayed(Duration.zero);

    // Same device, after a restart: the deletion was remembered locally.
    final restarted = _store(drive, settings: settings);
    final offer = await restarted.restore.findOffer();
    expect(offer.plan!.meals.map((m) => m.id), isNot(contains(removed.id)));
    expect(offer.plan!.meals, hasLength(1));
  });

  test('a backup that fails does not fail or undo logging a meal', () async {
    final drive = FakeDrive();
    final store = _store(drive);
    await store.backup.setEnabled(true);
    drive.failNext['folder'] = DriveFailure.offline;
    await store.logFood(food: app.sampleFood(), mealType: MealType.lunch);
    expect(await store.backup.backUpNow(), isFalse);
    expect(store.allMeals, hasLength(1));
    expect(store.backup.status.value.phase, BackupPhase.failed);
  });
}
