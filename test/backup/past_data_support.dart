// One device's past-data check and "Start fresh", wired over fakes.
import 'package:the_wong_nutrition/services/backup/account_reset_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/drive_session.dart';
import 'package:the_wong_nutrition/services/backup/past_data_service.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/backup/tombstone_log.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/health/health_write_service.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

import '../health/health_write_service_test.dart' show FakeHealthWriter;
import 'support.dart';

/// An account with records of every kind.
FakeAccount fullAccount({String owner = sampleOwner}) => FakeAccount(
  ownerId: owner,
  profile: sampleProfile(),
  meals: [
    sampleMeal('1', owner: owner, dateKey: '2026-11-03'),
    sampleMeal('2', owner: owner),
  ],
  hydration: [sampleWater('2026-12-20', 750), sampleWater('2026-12-21', 0)],
  bodyMetrics: [sampleMetric('1', owner: owner)],
  savedFoods: [sampleFood('1', owner: owner)],
  alerts: ['${owner}_alert_1'],
);

class PastDataRig {
  PastDataRig({
    FakeAccount? account,
    String? token = 'token-1',
    FakeDrive? drive,
    MemorySettingsStore? storage,
    DateTime? now,
  }) : account = account ?? fullAccount(),
       drive = drive ?? FakeDrive(),
       storage = storage ?? MemorySettingsStore(),
       clock = FakeClock(now ?? DateTime.utc(2026, 12, 28, 10, 15)) {
    session = DriveSession(auth: auth, client: this.drive)
      ..switchAccount(this.account.ownerId);
    if (token != null) auth.acceptToken(token);
    settings = DeviceSettings(this.storage);
    tombstones = TombstoneLog(settings, clock: () => clock.now);
    backup = BackupService(
      session: session,
      source: this.account,
      settings: settings,
      tombstones: tombstones,
      clock: () => clock.now,
    );
    restore = RestoreService(
      session: session,
      source: this.account,
      settings: settings,
      tombstones: tombstones,
    );
    pastData = PastDataService(
      session: session,
      source: this.account,
      eraser: this.account,
      settings: settings,
      tombstones: tombstones,
      restore: restore,
    );
    healthWrite = HealthWriteService(
      writer: health,
      settings: settings,
      source: this.account,
    );
    reset = AccountResetService(
      session: session,
      source: this.account,
      eraser: this.account,
      settings: settings,
      tombstones: tombstones,
      backup: backup,
      restore: restore,
      pastData: pastData,
      healthWrite: healthWrite,
      clock: () => clock.now,
      wait: (_) async => waits++,
    );
  }

  final FakeAccount account;
  final FakeDrive drive;
  final MemorySettingsStore storage;
  final FakeClock clock;
  final FakeDriveAuth auth = FakeDriveAuth();
  final FakeHealthWriter health = FakeHealthWriter();
  late final DriveSession session;
  late final DeviceSettings settings;
  late final TombstoneLog tombstones;
  late final BackupService backup;
  late final RestoreService restore;
  late final PastDataService pastData;
  late final HealthWriteService healthWrite;
  late final AccountResetService reset;
  int waits = 0;

  /// Signs out (null) or switches to another account, as the store does.
  void signInAs(String? ownerId, {String? token}) {
    account.ownerId = ownerId;
    session.switchAccount(ownerId);
    backup.accountChanged();
    restore.accountChanged();
    pastData.accountChanged();
    if (token != null) auth.acceptToken(token);
  }

  /// Puts [snapshot] in Drive as the latest backup.
  void putLatest(BackupSnapshot snapshot) =>
      drive.put(DriveBackupFile.latestName, BackupCodec.encode(snapshot));

  BackupSnapshot? latestInDrive() {
    final content = drive.contentOf(DriveBackupFile.latestName);
    return content == null ? null : BackupCodec.decode(content).snapshot;
  }

  List<String> get safetyCopies => [
    for (final name in drive.names)
      if (DriveBackupFile(id: '', name: name).isBeforeReset) name,
  ];

  void dispose() {
    backup.dispose();
    restore.dispose();
    pastData.dispose();
    healthWrite.dispose();
  }
}
