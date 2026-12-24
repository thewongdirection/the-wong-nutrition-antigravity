// Nothing in the health, backup, restore and burned-calories paths prints
// what a person recorded, their email or a token. Sample values only: each
// one below is distinctive so it can be searched for.
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/firebase/firebase_config.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/health/active_energy_reader.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

import 'support.dart';

const _mealName = 'Quokka Stew';
const _personName = 'Zed Sample';

/// Values that must never appear in a printed line.
const _secrets = <String>[
  fakeToken,
  fakeTokenB,
  'token-2',
  fakeGeminiKey,
  fakeEmail,
  _personName,
  _mealName,
  '7391', // the meal's energy
  '83.25', // a body weight
  '4321', // burned calories
  '1750', // water
  'Bearer',
];

/// Runs [body] and returns everything it printed, through `print` or
/// `debugPrint`.
Future<List<String>> _printed(Future<void> Function() body) async {
  final lines = <String>[];
  final previous = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) => lines.add(message ?? '');
  try {
    lines.addAll(await capturePrints(body));
  } finally {
    debugPrint = previous;
  }
  return lines;
}

void _expectNoSecrets(List<String> lines) {
  for (final line in lines) {
    for (final secret in _secrets) {
      expect(line.contains(secret), isFalse, reason: 'printed "$secret" in: $line');
    }
  }
}

/// A signed-in user for the error logger, with sample details only.
class _SampleUser implements User {
  @override
  String get uid => 'sampleUid0123456789';

  @override
  String? get email => fakeEmail;

  @override
  bool get emailVerified => true;

  @override
  bool get isAnonymous => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('the source of these features has no print, debugPrint or log call', () {
    final files = [
      ...Directory('lib/services/backup').listSync(),
      ...Directory('lib/services/health').listSync(),
      File('lib/services/device_settings.dart'),
      File('lib/services/local_settings_store.dart'),
      File('lib/widgets/google_health_backup_card.dart'),
      File('lib/widgets/restore_sheet.dart'),
      File('lib/widgets/calorie_figures.dart'),
    ].whereType<File>().where((f) => f.path.endsWith('.dart')).toList();
    expect(files.length, greaterThanOrEqualTo(28));
    final printing = RegExp(r'\b(print|debugPrint|debugPrintStack|log)\s*\(|stdout|stderr|dart:developer');
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].split('//').first;
        expect(printing.hasMatch(code), isFalse, reason: '${file.path}:${i + 1}');
      }
    }
  });

  test('a whole session in the app prints no record, email, key or token', () async {
    final drive = HookedDrive();
    final writer = RecordingHealthWriter();
    final reader = ScriptedEnergyReader(kcal: 4321.5);
    final auth = FakeDriveAuth(token: fakeToken);
    final secrets = MemorySecretStore();
    final lines = await _printed(() async {
      final store = appStore(
        drive: drive,
        auth: auth,
        health: writer,
        energy: reader,
        secrets: secrets,
        settings: MemorySettingsStore(),
      );
      await store.loadDeviceSettings();
      await store.photoAnalyzer.saveUserGeminiApiKey(fakeGeminiKey);
      await store.saveProfile(
        UserProfile.defaults().copyWith(displayName: _personName, email: fakeEmail),
      );

      // Health Connect: allowed, then failing, then throwing.
      await store.healthWrite.enable();
      await store.logFood(food: bowl(calories: 7391, name: _mealName), mealType: MealType.lunch);
      writer.permitted = false;
      await store.logFood(food: bowl(calories: 7391, name: _mealName), mealType: MealType.dinner);
      writer.throwOnWrite = true;
      for (var i = 0; i < 7; i++) {
        await store.addWater(250);
      }
      expect(store.selectedDayWaterMl, 1750);
      await store.deleteMeal(store.allMeals.first);
      await store.saveBodyMetric(BodyMetric(
        id: '',
        ownerId: '',
        dateKey: store.selectedDateKey,
        weightKg: 83.25,
        source: 'manual',
        recordedAt: DateTime.now().toUtc().toIso8601String(),
      ));
      await settle();

      // Burned calories: read, failed read, permission gone, asked again.
      await store.refreshBurned(force: true);
      reader.kcal = null;
      await store.refreshBurned(force: true);
      reader.access = ActiveEnergyAccess.denied;
      await store.refreshBurned(force: true);
      await store.allowActivityData();

      // Backup: working, then every kind of failure, then an expired token.
      await store.backup.setEnabled(true);
      expect(await store.backup.backUpNow(), isTrue);
      for (final failure in DriveFailure.values) {
        for (final verb in ['folder', 'list', 'download', 'upload']) {
          drive.failAlways[verb] = failure;
          await store.backup.backUpNow();
          drive.failAlways.clear();
          if (auth.accessToken == null) await store.backup.reconnect();
        }
      }
      drive.afterCall = (index, call) => throw StateError('sample crash with $fakeToken');
      await store.backup.backUpNow();
      drive.afterCall = null;
      auth.now = auth.now.add(const Duration(hours: 2));
      await store.backup.backUpNow();
      await store.backup.reconnect();
      expect(await store.backup.backUpNow(), isTrue);

      // Restore: a good backup into a second phone, a damaged one, "Not now".
      final other = appStore(drive: drive, settings: MemorySettingsStore());
      final offer = await other.restore.findOffer();
      expect(offer.kind, RestoreOfferKind.available);
      await other.restore.dismiss(offer);
      await other.restore.restore(offer);
      await other.restore.checkAfterSignIn();
      final id = drive.idOf(latestFile)!;
      final good = drive.files[id]!.content;
      drive.files[id] = (name: latestFile, content: good.substring(0, good.length ~/ 2));
      final damaged = await other.restore.findOffer();
      await other.restore.restore(damaged);
      for (final failure in DriveFailure.values) {
        drive.failAlways['download'] = failure;
        await other.restore.findOffer();
        drive.failAlways.clear();
        if (auth.accessToken == null) await other.backup.reconnect();
      }
      await store.signOut();
    });
    _expectNoSecrets(lines);
    for (final line in lines) {
      expect(line.contains('"meals"'), isFalse, reason: 'a backup file was printed');
      expect(line.contains('schemaVersion'), isFalse, reason: 'a backup file was printed');
    }
  });

  test('the services by themselves print nothing at all, whatever fails', () async {
    final lines = await _printed(() async {
      for (final failure in DriveFailure.values) {
        for (var at = 0; at < 6; at++) {
          final device = Device(
            source: FakeSource(
              profile: sampleProfile().copyWith(displayName: _personName, email: fakeEmail),
              meals: [sampleMeal('1', calories: 7391), sampleMeal('2', calories: 7391)],
              hydration: [sampleWater('2026-12-20', 1750)],
              bodyMetrics: [sampleMetric('1', weightKg: 83.25)],
            ),
          );
          await device.backup.setEnabled(true);
          await device.backup.backUpNow();
          await device.deleteMeal('owner1_meal_2');
          device.drive.restart();
          device.drive.failAt[at] = failure;
          await device.backup.backUpNow();
          final fresh = Device(drive: device.drive, source: FakeSource());
          device.drive.restart();
          device.drive.failAt[at] = failure;
          final offer = await fresh.restore.findOffer();
          fresh.source.failOnWrite = 2;
          await fresh.restore.restore(offer);
          await fresh.restore.checkAfterSignIn();
        }
      }
      // Files that cannot be read.
      for (final content in ['', '{', 'not a backup', '{"schemaVersion":1,"meals":"$_mealName"}']) {
        final device = Device();
        device.drive.put(latestFile, content);
        await device.restore.findOffer();
        await device.restore.checkAfterSignIn();
        BackupCodec.decode(content);
      }
    });
    expect(lines, isEmpty);
  });

  test('a failed write to the cloud is not logged with the person\'s email', () async {
    final lines = await _printed(() async {
      FirestoreErrorInfo.logAndFormat(
        StateError('permission-denied (sample)'),
        FirestoreOperationType.write,
        'mealEntries/sampleUid0123456789_meal_1',
        currentUser: _SampleUser(),
      );
    });
    // BUG: lib/firebase/firebase_config.dart:98 and :103-105 (the print is line 104). In a debug
    // build every failed Firestore write, the restore writes
    // (lib/services/nutrition_store.dart:987-1004) included, is printed
    // with the signed-in person's email address and account id. Expected:
    // nothing in these paths prints an email. Actual: `Firestore Error:
    // {... "email": ...}` goes to the debug console and logcat. Release
    // builds print nothing.
    for (final line in lines) {
      expect(line.contains(fakeEmail), isFalse, reason: 'the email was printed');
    }
  });
}
