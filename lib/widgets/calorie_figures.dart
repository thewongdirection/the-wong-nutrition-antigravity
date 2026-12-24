import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../services/health/burned_calories_service.dart';
import '../services/health/calorie_budget.dart';
import '../theme/app_theme.dart';
import 'motion/animated_count.dart';

/// Eaten, burned and left as three labelled figures under the calorie ring,
/// with one plain line about the burned figure when there is something to
/// say about it.
class CalorieFigures extends StatelessWidget {
  const CalorieFigures({
    super.key,
    required this.budget,
    required this.status,
    required this.onAllowActivityData,
  });

  final CalorieBudget budget;
  final BurnedStatus status;

  /// Asks for permission to read active calories.
  final VoidCallback onAllowActivityData;

  /// The line under the figures, or null when the burned figure needs no
  /// explanation.
  String? get _statusLine => switch (status) {
        BurnedStatus.checking => null,
        BurnedStatus.signedOut => 'Sign in to bring in calories burned by activity.',
        BurnedStatus.unsupported => 'Burned calories come from Health Connect on Android.',
        BurnedStatus.unavailable => 'Health Connect is not available on this phone.',
        BurnedStatus.needsPermission => 'Burned calories come from Health Connect.',
        BurnedStatus.failed => 'Burned calories could not be read just now.',
        BurnedStatus.ready => budget.burnedIsInformationOnly
            ? 'Your goal already allows for activity, so burned is not added to left.'
            : null,
      };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fmt = NumberFormat('#,###');
    final burned = budget.burned;
    final left = budget.left.round();
    final line = _statusLine;

    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Figure(
                label: 'Eaten',
                value: budget.eaten,
                format: (shown) => fmt.format(shown.round()),
                semanticsLabel: 'Eaten ${fmt.format(budget.eaten.round())} kilocalories',
                color: colors.textPrimary,
              ),
            ),
            Expanded(
              child: _Figure(
                label: 'Burned',
                value: burned,
                format: (shown) => fmt.format(shown.round()),
                semanticsLabel: burned == null
                    ? 'Burned calories not available'
                    : 'Burned ${fmt.format(burned.round())} kilocalories from activity',
                color: colors.textPrimary,
              ),
            ),
            Expanded(
              child: _Figure(
                label: budget.exceeded ? 'Over' : 'Left',
                value: left.abs().toDouble(),
                format: (shown) => fmt.format(shown.round()),
                semanticsLabel: budget.exceeded
                    ? 'Over by ${fmt.format(left.abs())} kilocalories'
                    : 'Left ${fmt.format(left)} kilocalories',
                color: budget.exceeded ? colors.danger : colors.accent,
              ),
            ),
          ],
        ),
        if (line != null) ...[
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Text(
                line,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
              if (status == BurnedStatus.needsPermission)
                TextButton(
                  onPressed: onAllowActivityData,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: colors.accent,
                  ),
                  child: const Text('Allow activity data'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One number over its label. The number counts up like the ring's, and
/// shrinks to fit a narrow column instead of overflowing.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.value,
    required this.format,
    required this.semanticsLabel,
    required this.color,
  });

  final String label;

  /// Null shows a dash: the figure is not available.
  final double? value;
  final String Function(double value) format;
  final String semanticsLabel;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final numberStyle = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.3,
      color: color,
    );
    final shown = value;
    return Semantics(
      container: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: shown == null
                  ? Text('—', style: numberStyle.copyWith(color: context.colors.textMuted))
                  : AnimatedCount(value: shown, format: format, style: numberStyle),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
