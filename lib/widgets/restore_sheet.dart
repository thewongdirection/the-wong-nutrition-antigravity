import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../services/backup/account_notice.dart';
import '../services/backup/backup_snapshot.dart';
import '../services/backup/backup_status.dart';
import '../services/backup/restore_planner.dart';
import '../services/backup/restore_service.dart';
import '../services/nutrition_store.dart';
import '../theme/app_haptics.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';

/// Opens the restore sheet. With [offer] it shows what a sign-in check
/// already found; without one it looks in Google Drive first.
Future<void> showRestoreSheet(
  BuildContext context,
  NutritionStore store, {
  RestoreOffer? offer,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    backgroundColor: context.colors.surface,
    builder: (_) => RestoreSheet(store: store, initialOffer: offer),
  );
}

/// Says what a Drive backup holds that the account lacks, and restores it
/// when asked.
class RestoreSheet extends StatefulWidget {
  const RestoreSheet({super.key, required this.store, this.initialOffer});

  final NutritionStore store;
  final RestoreOffer? initialOffer;

  @override
  State<RestoreSheet> createState() => _RestoreSheetState();
}

class _RestoreSheetState extends State<RestoreSheet> {
  static const String unreadableMessage =
      'The backup could not be read, nothing was changed.';

  RestoreOffer? _offer;
  bool _restoring = false;
  int _written = 0;
  int _total = 0;
  RestoreOutcome? _outcome;

  RestoreService get _restore => widget.store.restore;

  @override
  void initState() {
    super.initState();
    _offer = widget.initialOffer;
    if (_offer == null) _look();
  }

  Future<void> _look() async {
    setState(() => _offer = null);
    final offer = await _restore.findOffer();
    if (mounted) setState(() => _offer = offer);
  }

  Future<void> _reconnect() async {
    await widget.store.backup.reconnect();
    if (mounted) await _look();
  }

  Future<void> _runRestore(RestoreOffer offer) async {
    setState(() {
      _restoring = true;
      _written = 0;
      _total = offer.plan?.total ?? 0;
    });
    final outcome = await _restore.restore(
      offer,
      onProgress: (written, total) {
        if (mounted) {
          setState(() {
            _written = written;
            _total = total;
          });
        }
      },
    );
    if (outcome.end == RestoreEnd.completed) AppHaptics.confirm();
    if (!mounted) return;
    setState(() {
      _restoring = false;
      _outcome = outcome;
    });
  }

  Future<void> _notNow(RestoreOffer offer) async {
    await _restore.dismiss(offer);
    if (mounted) Navigator.of(context).pop();
  }

  void _close() => Navigator.of(context).pop();

  static String _backupTime(String createdAtUtc) {
    final time = BackupTime.parse(createdAtUtc)?.toLocal();
    if (time == null) return '';
    return '${DateFormat('d MMM y').format(time)} at ${DateFormat.Hm().format(time)}';
  }

  static List<String> _found(RestorePlan plan) => [
        if (plan.meals.isNotEmpty) AccountNotice.count(plan.meals.length, 'meal'),
        if (plan.hydration.isNotEmpty)
          AccountNotice.count(plan.hydration.length, 'day of water', 'days of water'),
        if (plan.bodyMetrics.isNotEmpty)
          AccountNotice.count(plan.bodyMetrics.length, 'body measurement'),
        if (plan.savedFoods.isNotEmpty)
          AccountNotice.count(plan.savedFoods.length, 'saved food'),
        if (plan.profile != null) 'Profile and goals',
      ];

  static String _outcomeText(RestoreOutcome outcome) {
    final records = AccountNotice.count(outcome.written, 'record');
    return switch (outcome.end) {
      RestoreEnd.completed => 'Restored $records.',
      RestoreEnd.failed =>
        'The restore stopped after ${outcome.written} of ${outcome.total} records. '
            'Run it again to continue; nothing will be added twice.',
      RestoreEnd.cancelled =>
        'The restore stopped because the account signed out. '
            '${outcome.written} of ${outcome.total} records were written.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final body = TextStyle(fontSize: 14, color: colors.textPrimary);
    final muted = TextStyle(fontSize: 13, color: colors.textSecondary);
    final offer = _offer;
    final outcome = _outcome;
    final plan = offer?.plan;

    final content = <Widget>[];
    final actions = <Widget>[];
    final closeButton = OutlinedButton(onPressed: _close, child: const Text('Close'));

    if (outcome != null) {
      content.add(Semantics(
        liveRegion: true,
        child: Text(_outcomeText(outcome), style: body),
      ));
      actions.add(FilledButton(onPressed: _close, child: const Text('Done')));
    } else if (_restoring) {
      final label = 'Restoring $_written of $_total';
      content.addAll([
        Semantics(liveRegion: true, child: Text(label, style: body)),
        const SizedBox(height: 12),
        // A measured bar: it moves only as records are written, so it is
        // not hidden when the person asked for less motion.
        LinearProgressIndicator(
          value: _total == 0 ? null : _written / _total,
          semanticsLabel: 'Restore progress',
          semanticsValue: label,
        ),
      ]);
    } else if (offer == null) {
      content.add(Row(
        children: [
          if (!AppMotion.reduced(context)) ...[
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(child: Text('Looking for a backup in Google Drive…', style: body)),
        ],
      ));
    } else {
      if (offer.latestWasUnreadable) {
        content.addAll([
          Text(unreadableMessage, style: body),
          const SizedBox(height: 8),
        ]);
      }
      switch (offer.kind) {
        case RestoreOfferKind.available:
          final range = plan!.dateRange;
          final rangeText =
              range == null ? '' : AccountNotice.formatRange(range.first, range.last);
          final copyDay = offer.copyDateKey == null
              ? null
              : AccountNotice.formatDay(offer.copyDateKey!);
          content.addAll([
            if (offer.latestWasUnreadable && copyDay != null) ...[
              Text('An earlier copy from $copyDay can be restored instead.', style: body),
              const SizedBox(height: 8),
            ],
            Text('Backup made ${_backupTime(plan.backupCreatedAtUtc)}', style: muted),
            const SizedBox(height: 10),
            Text('It has records your account does not:', style: body),
            const SizedBox(height: 6),
            for (final line in _found(plan))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_rounded, size: 18, color: colors.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(line, style: body.copyWith(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            if (rangeText.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Dated $rangeText.', style: muted),
            ],
            const SizedBox(height: 8),
            Text(
              'Restoring adds these to your account. Nothing you have now is '
              'replaced by an older copy.',
              style: muted,
            ),
          ]);
          actions.addAll([
            FilledButton(
              onPressed: () => _runRestore(offer),
              child: const Text('Restore'),
            ),
            OutlinedButton(
              onPressed: () => _notNow(offer),
              child: const Text('Not now'),
            ),
          ]);
        case RestoreOfferKind.upToDate:
          content.add(Text(
            offer.latestWasUnreadable
                ? 'Your account already has everything in the earlier copy.'
                : 'Your account already has everything in the backup.',
            style: body,
          ));
          actions.add(closeButton);
        case RestoreOfferKind.noBackup:
          content.add(Text('No backup was found in Google Drive.', style: body));
          actions.add(closeButton);
        case RestoreOfferKind.unreadable:
          content.add(Text(unreadableMessage, style: body));
          actions.add(closeButton);
        case RestoreOfferKind.needsReconnect:
          content.add(Text('Reconnect Google Drive to look for a backup.', style: body));
          actions.addAll([
            FilledButton(
              onPressed: _reconnect,
              child: const Text('Reconnect Google Drive'),
            ),
            closeButton,
          ]);
        case RestoreOfferKind.failed:
          content.add(Text(
            'The backup could not be checked. ${describeDriveFailure(offer.failure)}',
            style: body,
          ));
          actions.addAll([
            FilledButton(onPressed: _look, child: const Text('Try again')),
            closeButton,
          ]);
        case RestoreOfferKind.unavailable:
          content.add(Text(
            'Sign in with Google to restore from Google Drive.',
            style: body,
          ));
          actions.add(closeButton);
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
              child: const Text(
                'Restore from Google Drive',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 12),
            ...content,
            if (actions.isNotEmpty) const SizedBox(height: 16),
            for (final action in actions)
              Padding(padding: const EdgeInsets.only(top: 8), child: action),
          ],
        ),
      ),
    );
  }
}
