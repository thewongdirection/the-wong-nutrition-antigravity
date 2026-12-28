// Helpers for the past-data acceptance suite ("Past data found": restore it
// or start fresh). Sample data only: no real person, account or credential.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_data_source.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';

import '../backup/past_data_support.dart';
import 'support.dart';

export '../backup/past_data_support.dart';

const String otherOwner = 'ownerB';

/// A [FakeAccount] that can run a hook once a removal or a restore write
/// has been applied: the moment a person could sign out "while the write
/// was in the air".
class HookedAccount extends FakeAccount {
  HookedAccount({
    super.ownerId,
    super.profile,
    super.meals,
    super.hydration,
    super.bodyMetrics,
    super.savedFoods,
    super.alerts,
  });

  /// Runs after change number [index] (from 0, removals and restore
  /// writes counted together).
  void Function(int index)? afterChange;
  int changes = 0;

  Future<void> _then(Future<void> Function() change) async {
    await change();
    final index = changes++;
    afterChange?.call(index);
  }

  @override
  Future<void> eraseAlert(String id) => _then(() => super.eraseAlert(id));
  @override
  Future<void> eraseMeal(String id) => _then(() => super.eraseMeal(id));
  @override
  Future<void> eraseHydration(String dateKey) => _then(() => super.eraseHydration(dateKey));
  @override
  Future<void> eraseBodyMetric(String id) => _then(() => super.eraseBodyMetric(id));
  @override
  Future<void> eraseSavedFood(String id) => _then(() => super.eraseSavedFood(id));
  @override
  Future<void> resetProfile() => _then(super.resetProfile);
  @override
  Future<void> restoreProfile(UserProfile restored) => _then(() => super.restoreProfile(restored));
  @override
  Future<void> restoreMeal(MealEntry meal) => _then(() => super.restoreMeal(meal));
  @override
  Future<void> restoreHydration(HydrationRecord day) => _then(() => super.restoreHydration(day));
  @override
  Future<void> restoreBodyMetric(BodyMetric metric) =>
      _then(() => super.restoreBodyMetric(metric));
  @override
  Future<void> restoreSavedFood(FoodItem food) => _then(() => super.restoreSavedFood(food));
}

/// The account every scenario starts from: two meals, a day of water and
/// an empty day, a body measurement, a saved food, an alert and a profile.
HookedAccount sampleAccount({String owner = sampleOwner}) {
  final full = fullAccount(owner: owner);
  return HookedAccount(
    ownerId: owner,
    profile: profileOf(owner),
    meals: full.meals,
    hydration: full.hydration,
    bodyMetrics: full.bodyMetrics,
    savedFoods: full.savedFoods,
    alerts: full.alerts,
  );
}

UserProfile profileOf(String owner, {String updatedAt = '2026-12-01T00:00:00.000Z'}) =>
    UserProfile.defaults(ownerId: owner).copyWith(updatedAt: updatedAt);

/// A backup of [owner]'s holding one meal the sample account has ("2") and
/// one record of each kind it lacks.
BackupSnapshot sampleBackup({String owner = sampleOwner}) => sampleSnapshot(
      profile: profileOf(owner),
      meals: [sampleMeal('2', owner: owner), sampleMeal('7', owner: owner, dateKey: '2026-10-09')],
      hydration: [sampleWater('2026-12-19', 300)],
      bodyMetrics: [sampleMetric('9', owner: owner, dateKey: '2026-10-10')],
      savedFoods: [sampleFood('9', owner: owner)],
    );

/// What one device has written, to compare with later.
typedef RigState = ({
  Map<String, ({String name, String content})> files,
  Map<String, String> settings,
  int erased,
  int writes,
  int calls,
});

/// One device wired over hooked fakes.
class HookedRig {
  HookedRig({
    HookedAccount? account,
    HookedDrive? drive,
    HookedSettingsStore? storage,
    String? token = fakeToken,
    DateTime? now,
  })  : account = account ?? sampleAccount(),
        drive = drive ?? HookedDrive(),
        storage = storage ?? HookedSettingsStore() {
    rig = PastDataRig(
      account: this.account,
      drive: this.drive,
      storage: this.storage,
      token: token,
      now: now,
    );
    addTearDown(rig.dispose);
  }

  final HookedAccount account;
  final HookedDrive drive;
  final HookedSettingsStore storage;
  late final PastDataRig rig;

  /// The Drive files, the device's settings and the account's change log
  /// as they are now, to compare with later.
  RigState state() => (
            files: Map.of(drive.files),
            settings: Map.of(storage.values),
            erased: account.erased.length,
            writes: account.writes.length,
            calls: drive.calls.length,
          );

  /// Checks that nothing was written anywhere since [before], and that
  /// Drive was not asked for anything more.
  void expectUntouchedSince(
    RigState before, {
    required String reason,
  }) {
    expect(account.erased.length, before.erased, reason: '$reason: removals');
    expect(account.writes.length, before.writes, reason: '$reason: restore writes');
    expect(drive.files, before.files, reason: '$reason: Drive files');
    expect(drive.calls.length, before.calls, reason: '$reason: Drive calls');
    expect(storage.values, before.settings, reason: '$reason: device settings');
  }

  List<String> get safetyCopies => rig.safetyCopies;

  BackupSnapshot? decoded(String name) {
    final content = drive.contentOf(name);
    return content == null ? null : BackupCodec.decode(content).snapshot;
  }
}

/// The records a backup file holds, list by list, each as canonical text
/// and sorted, so two files (or a file and an account) can be compared
/// record for record.
Map<String, List<String>> heldByFile(String content) {
  final file = jsonDecode(content) as Map<String, dynamic>;
  return {
    for (final list in const ['meals', 'hydration', 'bodyMetrics', 'savedFoods'])
      list: [for (final record in file[list] as List) jsonEncode(record)]..sort(),
    'profile': [jsonEncode(file['profile'])],
  };
}

Map<String, List<String>> heldByRecords(AccountRecords records) => heldByFile(
      BackupCodec.encode(BackupSnapshot(
        createdAtUtc: '2026-01-01T00:00:00.000Z',
        profile: records.profile,
        meals: records.meals,
        hydration: records.hydration,
        bodyMetrics: records.bodyMetrics,
        savedFoods: records.savedFoods,
        deleted: const [],
      )),
    );

/// [a] and [b] as one account, a record of [b] replacing [a]'s of the same id.
AccountRecords union(AccountRecords a, AccountRecords b) => AccountRecords(
      profile: a.profile ?? b.profile,
      meals: {for (final m in [...b.meals, ...a.meals]) m.id: m}.values.toList(),
      hydration: {for (final d in [...b.hydration, ...a.hydration]) d.dateKey: d}.values.toList(),
      bodyMetrics: {for (final m in [...b.bodyMetrics, ...a.bodyMetrics]) m.id: m}.values.toList(),
      savedFoods: {for (final f in [...b.savedFoods, ...a.savedFoods]) f.id: f}.values.toList(),
    );

AccountRecords recordsOf(BackupSnapshot backup) => AccountRecords(
      profile: backup.profile,
      meals: backup.meals,
      hydration: backup.hydration,
      bodyMetrics: backup.bodyMetrics,
      savedFoods: backup.savedFoods,
    );

/// Whether [content] holds every record of [records] (compared decoded).
bool fileHoldsAll(String content, AccountRecords records) {
  final file = heldByFile(content);
  final wanted = heldByRecords(records);
  return const ['meals', 'hydration', 'bodyMetrics', 'savedFoods']
      .every((list) => wanted[list]!.every(file[list]!.contains));
}

String beforeResetName(int n) => DriveBackupFile.beforeResetNameFor(
      DateTime.utc(2026, 11, 1, 8).add(Duration(hours: n)),
    );
