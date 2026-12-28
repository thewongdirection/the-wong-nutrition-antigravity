import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../services/backup/backup_status.dart';
import '../services/backup/drive_auth.dart';
import '../services/health/health_write_service.dart';
import '../services/health/health_writer.dart';
import '../services/nutrition_store.dart';
import '../theme/app_haptics.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import 'past_data_sheet.dart';
import 'restore_sheet.dart';

/// The Profile card for writing to Health Connect, for backing up to and
/// restoring from the signed-in account's Google Drive, and for the past
/// data the account holds.
class GoogleHealthBackupCard extends StatefulWidget {
  const GoogleHealthBackupCard({super.key, required this.store});

  final NutritionStore store;

  @override
  State<GoogleHealthBackupCard> createState() => _GoogleHealthBackupCardState();
}

class _GoogleHealthBackupCardState extends State<GoogleHealthBackupCard> {
  bool _healthBusy = false;
  bool _reconnecting = false;

  NutritionStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    // The Drive token may have expired since the status was last worked out.
    _store.backup.refreshStatus();
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setHealthWrite(bool on) async {
    if (!on) {
      await _store.healthWrite.disable();
      return;
    }
    setState(() => _healthBusy = true);
    final access = await _store.healthWrite.enable();
    if (!mounted) return;
    setState(() => _healthBusy = false);
    switch (access) {
      case HealthWriteAccess.granted:
        AppHaptics.confirm();
        _say('Meals and water will now be saved to Health Connect.');
      case HealthWriteAccess.denied:
        _say('Health Connect permission was not given, so this stays off.');
      case HealthWriteAccess.unavailable:
        _say('Health Connect is not available on this phone, so this stays off.');
      case HealthWriteAccess.unsupported:
        _say('Health Connect is Android only.');
    }
  }

  Future<void> _setBackup(bool on) async {
    AppHaptics.selection();
    await _store.backup.setEnabled(on);
  }

  Future<void> _backUpNow() async {
    final done = await _store.backup.backUpNow();
    if (done) {
      AppHaptics.confirm();
      _say('Backed up to Google Drive.');
    }
  }

  Future<void> _reconnect() async {
    setState(() => _reconnecting = true);
    final result = await _store.backup.reconnect();
    if (!mounted) return;
    setState(() => _reconnecting = false);
    _say(switch (result) {
      DriveConnectResult.connected => 'Google Drive connected.',
      DriveConnectResult.cancelled => 'Google Drive was not connected.',
      DriveConnectResult.failed => 'Could not connect Google Drive. Try again.',
      DriveConnectResult.unsupported => 'Google Drive needs cloud sync, which is off here.',
    });
  }

  static String _formatTime(DateTime time) =>
      'on ${DateFormat('d MMM').format(time)} at ${DateFormat.Hm().format(time)}';

  String _healthSubtitle(HealthWriteState state, int waiting) {
    if (!_store.healthWrite.isSupported) return 'Health Connect is Android only.';
    final line = switch (state) {
      HealthWriteState.off =>
        'Saves each meal and water change to Health Connect on this phone.',
      HealthWriteState.on => 'Each meal and water change is saved to Health Connect.',
      HealthWriteState.onWithProblem =>
        'Health Connect did not accept the last change. Check its permissions.',
    };
    if (waiting == 0 || state == HealthWriteState.off) return line;
    return '$line ${waiting == 1 ? '1 change' : '$waiting changes'} waiting to sync.';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final subtitleStyle = TextStyle(fontSize: 12, color: colors.textSecondary);
    const titleStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

    return ListenableBuilder(
      listenable: Listenable.merge([
        _store.healthWrite.state,
        _store.healthWrite.waiting,
        _store.backup.status,
      ]),
      builder: (context, _) {
        final healthState = _store.healthWrite.state.value;
        final status = _store.backup.status.value;
        final canUseDrive = status.phase != BackupPhase.unavailable &&
            status.phase != BackupPhase.signedOut;
        final statusText = status.describe(_formatTime);
        final isProblem = status.phase == BackupPhase.failed ||
            status.phase == BackupPhase.tooLarge ||
            status.phase == BackupPhase.needsReconnect;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Google Health and backup',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Write meals and water to Health Connect',
                    style: titleStyle,
                  ),
                  subtitle: Text(
                    _healthSubtitle(healthState, _store.healthWrite.waiting.value),
                    style: subtitleStyle,
                  ),
                  value: healthState != HealthWriteState.off,
                  onChanged: _store.healthWrite.isSupported && !_healthBusy
                      ? _setHealthWrite
                      : null,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Back up to Google Drive', style: titleStyle),
                  subtitle: Text(
                    'Saves your records to a folder named The Wong Nutrition in '
                    'your Google Drive.',
                    style: subtitleStyle,
                  ),
                  value: canUseDrive && _store.backup.enabled,
                  onChanged: canUseDrive ? _setBackup : null,
                ),
                const SizedBox(height: 6),
                Semantics(
                  container: true,
                  liveRegion: true,
                  label: 'Backup status: $statusText',
                  child: ExcludeSemantics(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: _StatusIcon(
                            phase: status.phase,
                            color: isProblem ? colors.warning : colors.accent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (status.phase == BackupPhase.needsReconnect) ...[
                  FilledButton.icon(
                    onPressed: _reconnecting ? null : _reconnect,
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: const Text('Reconnect Google Drive'),
                  ),
                  const SizedBox(height: 8),
                ],
                OutlinedButton.icon(
                  onPressed: status.phase == BackupPhase.idle ||
                          status.phase == BackupPhase.failed ||
                          status.phase == BackupPhase.tooLarge
                      ? _backUpNow
                      : null,
                  icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                  label: const Text('Back up now'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: canUseDrive ? () => showRestoreSheet(context, _store) : null,
                  icon: const Icon(Icons.settings_backup_restore_rounded, size: 18),
                  label: const Text('Restore from Google Drive'),
                ),
                const SizedBox(height: 4),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: _store.backupOwnerId != null,
                  leading: const Icon(Icons.manage_history_rounded),
                  title: const Text('Past data in your Google account', style: titleStyle),
                  subtitle: Text(
                    'See what your account and its Drive backup hold, then restore '
                    'it or delete it all and start fresh.',
                    style: subtitleStyle,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showPastDataSheet(context, _store),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The small mark beside the status line: a spinner while a backup runs
/// (a still icon when the person asked for less motion).
class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.phase, required this.color});

  final BackupPhase phase;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (phase == BackupPhase.backingUp && !AppMotion.reduced(context)) {
      return SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      );
    }
    final icon = switch (phase) {
      BackupPhase.waitingForRecords => Icons.cloud_download_outlined,
      BackupPhase.backingUp => Icons.cloud_sync_outlined,
      BackupPhase.idle => Icons.cloud_done_outlined,
      BackupPhase.failed ||
      BackupPhase.tooLarge ||
      BackupPhase.needsReconnect =>
        Icons.error_outline_rounded,
      BackupPhase.off ||
      BackupPhase.signedOut ||
      BackupPhase.unavailable =>
        Icons.cloud_off_outlined,
    };
    return Icon(icon, size: 16, color: color);
  }
}
