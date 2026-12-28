import 'package:material_ui/material_ui.dart';

import '../services/backup/account_notice.dart';
import '../services/backup/account_reset_service.dart';
import '../services/backup/backup_status.dart';
import '../services/backup/drive_backup_client.dart';
import '../services/backup/past_data_check.dart';
import '../services/backup/restore_service.dart';
import '../services/nutrition_store.dart';
import '../theme/app_haptics.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';

/// Opens the "Past data found" sheet. With [summary] it shows what the
/// check after a sign-in already found; without one it looks first.
Future<void> showPastDataSheet(
  BuildContext context,
  NutritionStore store, {
  PastDataSummary? summary,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    backgroundColor: context.colors.surface,
    builder: (_) => PastDataSheet(store: store, initialSummary: summary),
  );
}

/// How "Start fresh" ended, in plain words.
String describeResetOutcome(ResetOutcome outcome) {
  final copy = switch (outcome.safetyCopy) {
    SafetyCopyState.saved =>
      ' A safety copy named ${outcome.safetyCopyName} is in the folder '
          '${DriveBackupClient.folderName} in your Google Drive.',
    SafetyCopyState.nothingToSave => '',
    SafetyCopyState.none => ' No safety copy was saved.',
  };
  final health = switch (outcome.health) {
    HealthCleanup.off => '',
    HealthCleanup.removed => ' The Health Connect records were removed too.',
    HealthCleanup.incomplete =>
      ' Health Connect did not accept every removal; the rest will be tried again.',
  };
  final progress = '${outcome.deleted} of ${AccountNotice.count(outcome.total, 'record')}';
  switch (outcome.end) {
    case ResetEnd.completed:
      final backup = switch (outcome.backup) {
        BackupAfterReset.replaced => ' The backup in Google Drive was replaced.',
        BackupAfterReset.notNeeded => '',
        BackupAfterReset.otherAccount =>
          ' The backup in Google Drive was made from another account, so it was '
              'left alone.',
        BackupAfterReset.notReplaced =>
          ' Google Drive is not connected, so a backup there may still hold the '
              'old records. Reconnect Google Drive and back up to replace it.',
      };
      return 'Everything was deleted. You are starting fresh.$copy$backup$health';
    case ResetEnd.notLoaded:
      return 'Your records have not finished loading, so nothing was changed. '
          'Try again in a moment.';
    case ResetEnd.safetyCopyNeeded:
      return 'The safety copy could not be saved, so nothing was deleted.';
    case ResetEnd.cancelled:
      return 'Start fresh stopped because the account signed out. '
          '$progress were deleted. Nothing more was changed.';
    case ResetEnd.failed:
      return switch (outcome.failedStep) {
        ResetStep.deleting =>
          'Start fresh stopped after deleting $progress. '
              'Run it again to continue.$copy$health',
        ResetStep.backup =>
          'Your records were deleted, but the backup in Google Drive could not be '
              'replaced, so it still holds the old ones. Run Start fresh again to '
              'finish.$copy$health',
        ResetStep.safetyCopy || null =>
          'Start fresh stopped unexpectedly. Run it again to continue.',
      };
  }
}

enum _Stage { found, confirm, restoring, resetting, done }

/// Says what past data the signed-in Google account holds, in its cloud
/// records and in its Google Drive backup, and offers to restore it or to
/// delete it all and start fresh.
class PastDataSheet extends StatefulWidget {
  const PastDataSheet({super.key, required this.store, this.initialSummary});

  final NutritionStore store;
  final PastDataSummary? initialSummary;

  @override
  State<PastDataSheet> createState() => _PastDataSheetState();
}

class _PastDataSheetState extends State<PastDataSheet> {
  PastDataSummary? _summary;
  bool _looking = false;
  _Stage _stage = _Stage.found;

  bool _understood = false;
  bool _withoutCopy = false;

  /// Why the last try could not save a safety copy, with Drive's reason.
  SafetyCopyProblem? _copyProblem;
  DriveFailure? _copyFailure;

  int _written = 0;
  int _total = 0;
  ResetProgress _progress = const ResetProgress(ResetStep.safetyCopy);
  String _doneText = '';
  bool _succeeded = false;

  NutritionStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _summary = widget.initialSummary;
    if (_summary == null) _look();
  }

  /// Looks again. With [stage] the sheet stays on that step afterwards.
  Future<void> _look({_Stage stage = _Stage.found}) async {
    setState(() => _looking = true);
    final summary = await _store.pastData.look();
    if (!mounted) return;
    setState(() {
      _looking = false;
      _summary = summary;
      _stage = summary == null ? _Stage.found : stage;
      if (stage == _Stage.found) _clearConfirmation();
    });
  }

  void _clearConfirmation() {
    _understood = false;
    _withoutCopy = false;
    _copyProblem = null;
    _copyFailure = null;
  }

  Future<void> _reconnect() async {
    final stage = _stage;
    await _store.backup.reconnect();
    if (!mounted) return;
    setState(() {
      _copyProblem = null;
      _copyFailure = null;
    });
    await _look(stage: stage);
  }

  /// Says how a run ended when the sheet was closed while it was under
  /// way, so that it never ends unseen.
  static void _tellAfterClosing(ScaffoldMessengerState messenger, String text) {
    if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _restore(PastDataSummary summary) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _stage = _Stage.restoring;
      _written = 0;
      _total = summary.drive.toBringIn;
    });
    final outcome = await _store.pastData.restorePastData(
      summary,
      onProgress: (written, total) {
        if (mounted) {
          setState(() {
            _written = written;
            _total = total;
          });
        }
      },
    );
    final done = outcome.end == RestoreEnd.completed;
    if (done) AppHaptics.confirm();
    final text = !done
        ? AccountNotice.restoreOutcome(outcome)
        : outcome.total > 0
            ? '${AccountNotice.restoreOutcome(outcome)} '
                'Everything your account already had is kept.'
            : summary.drive.wasChecked
                ? 'Your account\'s records are kept. There was nothing to bring in '
                    'from Google Drive.'
                : 'Your account\'s records are kept. Google Drive was not checked, '
                    'so nothing was brought in from it.';
    if (!mounted) return _tellAfterClosing(messenger, text);
    setState(() {
      _stage = _Stage.done;
      _succeeded = done;
      _doneText = text;
    });
  }

  Future<void> _startFresh(PastDataSummary summary) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _stage = _Stage.resetting;
      _progress = const ResetProgress(ResetStep.safetyCopy);
    });
    final outcome = await _store.accountReset.startFresh(
      forOwner: summary.ownerId,
      withoutSafetyCopy: _withoutCopy,
      onProgress: (progress) {
        if (mounted) setState(() => _progress = progress);
      },
    );
    if (outcome.end == ResetEnd.completed) AppHaptics.confirm();
    if (!mounted) return _tellAfterClosing(messenger, describeResetOutcome(outcome));
    setState(() {
      if (outcome.end == ResetEnd.safetyCopyNeeded) {
        // Back to the confirmation, which now says why and offers a way on.
        _stage = _Stage.confirm;
        _copyProblem = outcome.safetyCopyProblem;
        _copyFailure = outcome.driveFailure;
        return;
      }
      _stage = _Stage.done;
      _succeeded = outcome.end == ResetEnd.completed;
      _doneText = describeResetOutcome(outcome);
    });
  }

  void _close() => Navigator.of(context).pop();

  static List<String> _kinds(PastDataCounts counts, {String? profileLine}) => [
        ...AccountNotice.kinds(
          meals: counts.meals,
          waterDays: counts.waterDays,
          bodyMetrics: counts.bodyMetrics,
          savedFoods: counts.savedFoods,
        ),
        if (counts.alerts > 0) AccountNotice.count(counts.alerts, 'alert'),
        if (counts.hasProfile && profileLine != null) profileLine,
      ];

  static String _range(PastDataCounts counts) {
    final first = counts.firstDay;
    final last = counts.lastDay;
    return first == null || last == null ? '' : AccountNotice.formatRange(first, last);
  }

  static String _copyProblemText(SafetyCopyProblem problem, DriveFailure? failure) =>
      switch (problem) {
        SafetyCopyProblem.notConnected => 'Google Drive is not connected.',
        SafetyCopyProblem.tooLarge => 'Your records are too many to fit in one copy.',
        SafetyCopyProblem.drive => describeDriveFailure(failure),
      };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final body = TextStyle(fontSize: 14, color: colors.textPrimary);
    final muted = TextStyle(fontSize: 13, color: colors.textSecondary);
    final summary = _summary;

    var title = 'Past data in your Google account';
    final content = <Widget>[];
    final actions = <Widget>[];
    final closeButton = OutlinedButton(onPressed: _close, child: const Text('Close'));

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: colors.textSecondary,
              ),
            ),
          ),
        );

    Widget line(String text, {IconData icon = Icons.check_rounded, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(child: Icon(icon, size: 18, color: color ?? colors.accent)),
              const SizedBox(width: 8),
              Expanded(child: Text(text, style: body.copyWith(fontWeight: FontWeight.w700))),
            ],
          ),
        );

    Widget progress(String label, double? value, String semanticsLabel) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(liveRegion: true, child: Text(label, style: body)),
            const SizedBox(height: 12),
            // A measured bar moves only as work is done, so it stays when
            // the person asked for less motion; an unmeasured one does not.
            if (value != null || !AppMotion.reduced(context))
              LinearProgressIndicator(
                value: value,
                semanticsLabel: semanticsLabel,
                semanticsValue: label,
              ),
          ],
        );

    if (_looking || summary == null) {
      content.add(_looking
          ? Row(
              children: [
                if (!AppMotion.reduced(context)) ...[
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text('Looking for past data in your Google account…', style: body),
                ),
              ],
            )
          : Text('Sign in with Google to look for past data.', style: body));
      if (!_looking) actions.add(closeButton);
    } else {
      switch (_stage) {
        case _Stage.found:
          title = summary.hasPastData ? 'Past data found' : 'No past data found';
          content.addAll(_foundContent(summary, body, muted, heading, line));
          actions.addAll([
            if (summary.hasPastData)
              FilledButton(
                onPressed: () => _restore(summary),
                child: const Text('Restore past data'),
              ),
            OutlinedButton(
              onPressed: _close,
              child: Text(summary.hasPastData ? 'Not now' : 'Close'),
            ),
            if (summary.canStartFresh) ...[
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Divider(height: 1),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Or delete everything and begin again. This cannot be undone.',
                  style: muted,
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.danger,
                  side: BorderSide(color: colors.danger),
                ),
                onPressed: () => setState(() => _stage = _Stage.confirm),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Start fresh'),
              ),
            ],
          ]);
        case _Stage.confirm:
          title = 'Delete everything and start fresh?';
          final needsNoCopyTick = _copyProblem != null ||
              summary.drive.check == DriveCheck.notConnected ||
              summary.drive.check == DriveCheck.unavailable;
          content.addAll(_confirmContent(summary, body, muted, heading, line));
          content.addAll([
            const SizedBox(height: 8),
            if (needsNoCopyTick)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _withoutCopy,
                onChanged: (value) => setState(() => _withoutCopy = value ?? false),
                title: Text('Delete without a safety copy', style: body),
              ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _understood,
              onChanged: (value) => setState(() => _understood = value ?? false),
              title: Text('I understand this cannot be undone', style: body),
            ),
          ]);
          actions.addAll([
            if (_copyProblem == SafetyCopyProblem.notConnected ||
                summary.drive.check == DriveCheck.notConnected)
              OutlinedButton(
                onPressed: _reconnect,
                child: const Text('Reconnect Google Drive'),
              ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.danger,
                foregroundColor: colors.onDanger,
              ),
              onPressed: _understood && (!needsNoCopyTick || _withoutCopy)
                  ? () => _startFresh(summary)
                  : null,
              child: const Text('Delete and start fresh'),
            ),
            OutlinedButton(
              onPressed: () => setState(() {
                _stage = _Stage.found;
                _clearConfirmation();
              }),
              child: const Text('Go back'),
            ),
          ]);
        case _Stage.restoring:
          title = 'Restoring past data';
          content.add(progress(
            'Restoring $_written of $_total',
            _total == 0 ? null : _written / _total,
            'Restore progress',
          ));
        case _Stage.resetting:
          title = 'Starting fresh';
          final deleting = _progress.step == ResetStep.deleting && _progress.total > 0;
          content.add(progress(
            switch (_progress.step) {
              ResetStep.safetyCopy => 'Saving a safety copy to Google Drive…',
              ResetStep.deleting => 'Deleting ${_progress.done} of ${_progress.total}',
              ResetStep.backup => 'Replacing the backup in Google Drive…',
            },
            deleting ? _progress.done / _progress.total : null,
            'Start fresh progress',
          ));
        case _Stage.done:
          title = _succeeded ? 'All done' : 'Stopped';
          content.add(Semantics(liveRegion: true, child: Text(_doneText, style: body)));
          actions.addAll(_succeeded
              ? [FilledButton(onPressed: _close, child: const Text('Done'))]
              : [
                  FilledButton(onPressed: _look, child: const Text('Try again')),
                  closeButton,
                ]);
      }
    }

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 4),
            ...content,
            if (actions.isNotEmpty) const SizedBox(height: 8),
            for (final action in actions)
              Padding(padding: const EdgeInsets.only(top: 8), child: action),
          ],
        ),
      ),
    );
  }

  /// What was found in each place, and what the two choices do.
  List<Widget> _foundContent(
    PastDataSummary summary,
    TextStyle body,
    TextStyle muted,
    Widget Function(String) heading,
    Widget Function(String, {IconData icon, Color? color}) line,
  ) {
    final account = summary.account;
    final drive = summary.drive;
    final accountRange = _range(account);
    final driveRange = _range(drive.counts);
    return [
      heading('In your account'),
      if (!account.hasAnything) Text('Nothing saved yet.', style: body),
      for (final kind in _kinds(account, profileLine: 'Profile and goals')) line(kind),
      if (accountRange.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text('Dated $accountRange.', style: muted),
      ],
      heading('In your Google Drive backup'),
      ...switch (drive.check) {
        DriveCheck.found => [
            Text(
              'Backup made ${AccountNotice.backupTime(drive.backupCreatedAtUtc ?? '')}',
              style: muted,
            ),
            const SizedBox(height: 4),
            for (final kind in _kinds(drive.counts)) line(kind),
            if (driveRange.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Dated $driveRange.', style: muted),
            ],
            const SizedBox(height: 4),
            Text(
              drive.toBringIn == 0
                  ? 'Your account already has everything in it.'
                  : '${AccountNotice.count(drive.toBringIn, 'record')} in it '
                      '${drive.toBringIn == 1 ? 'is' : 'are'} missing from your '
                      'account, or newer than your account\'s copy.',
              style: body,
            ),
          ],
        DriveCheck.none => [Text('No backup with records was found.', style: body)],
        DriveCheck.otherAccount => [
            Text(
              'The backup there was made from another account, so it is left alone.',
              style: body,
            ),
          ],
        DriveCheck.notConnected => [
            Text('Google Drive was not checked, because it is not connected.', style: body),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _reconnect,
              child: const Text('Reconnect Google Drive'),
            ),
          ],
        DriveCheck.unreadable => [
            Text('A backup is there, but it could not be read.', style: body),
          ],
        DriveCheck.failed => [
            Text(
              'Google Drive could not be checked. ${describeDriveFailure(drive.failure)}',
              style: body,
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _look, child: const Text('Try again')),
          ],
        DriveCheck.unavailable => [
            Text('Google Drive backup needs cloud sync, which is off here.', style: body),
          ],
      },
      if (summary.hasPastData) ...[
        const SizedBox(height: 12),
        Text(
          'Restore past data keeps everything in your account and adds what the '
          'backup has that your account lacks.',
          style: muted,
        ),
      ],
    ];
  }

  /// Exactly what "Start fresh" removes, and what it does first.
  List<Widget> _confirmContent(
    PastDataSummary summary,
    TextStyle body,
    TextStyle muted,
    Widget Function(String) heading,
    Widget Function(String, {IconData icon, Color? color}) line,
  ) {
    final colors = context.colors;
    final account = summary.account;
    final drive = summary.drive;
    final range = _range(account);
    final problem = _copyProblem;
    final removed = _kinds(account, profileLine: 'Profile and goals, set back to the defaults');
    final String safety;
    if (problem != null) {
      safety = 'The safety copy could not be saved, so nothing was deleted. '
          '${_copyProblemText(problem, _copyFailure)}';
    } else if (drive.check == DriveCheck.notConnected) {
      safety = 'Google Drive is not connected, so no safety copy can be saved first.';
    } else if (drive.check == DriveCheck.unavailable) {
      safety = 'No safety copy can be saved, because Google Drive backup needs '
          'cloud sync, which is off here.';
    } else {
      safety = 'First, a safety copy of everything is saved to the folder '
          '${DriveBackupClient.folderName} in your Google Drive. If it cannot be '
          'saved, nothing is deleted.';
    }
    final warn = problem != null ||
        drive.check == DriveCheck.notConnected ||
        drive.check == DriveCheck.unavailable;
    return [
      heading('Permanently removed from your Google account'),
      if (removed.isEmpty) Text('Your account holds no records.', style: body),
      for (final kind in removed)
        line(kind, icon: Icons.remove_circle_outline_rounded, color: colors.danger),
      if (range.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text('Dated $range.', style: muted),
      ],
      if (drive.check == DriveCheck.found ||
          (_store.backup.enabled && drive.check != DriveCheck.otherAccount)) ...[
        heading('Permanently removed from Google Drive'),
        line(
          drive.check == DriveCheck.found
              ? 'The latest backup, made '
                  '${AccountNotice.backupTime(drive.backupCreatedAtUtc ?? '')}, with '
                  '${AccountNotice.count(drive.counts.records, 'record')}. It is replaced '
                  'with an empty one.'
              : 'The latest backup. It is replaced with an empty one.',
          icon: Icons.remove_circle_outline_rounded,
          color: colors.danger,
        ),
      ],
      if (_store.healthWrite.enabled) ...[
        const SizedBox(height: 8),
        Text(
          'The meals and water this app saved to Health Connect on this phone are '
          'removed too.',
          style: body,
        ),
      ],
      const SizedBox(height: 12),
      Semantics(
        liveRegion: problem != null,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: warn ? colors.dangerContainer : colors.surfaceHigh,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            safety,
            style: body.copyWith(color: warn ? colors.onDangerContainer : null),
          ),
        ),
      ),
    ];
  }
}
