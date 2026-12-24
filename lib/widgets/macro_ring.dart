import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import '../theme/fluid_scale.dart';
import 'motion/animated_count.dart';
import 'ring_painter.dart';

/// A small ring showing how much of one macro goal has been eaten.
///
/// The ring springs to its value and the number counts up with it. Going over
/// the goal turns the ring and number to the danger colour.
class MacroRing extends StatelessWidget {
  const MacroRing({
    super.key,
    required this.label,
    required this.consumed,
    required this.goal,
    required this.color,
    this.unit = 'g',
  });

  final String label;
  final double consumed;
  final int goal;
  final Color color;
  final String unit;

  /// Space kept between neighbouring rings when they fill their slots.
  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final safeGoal = goal <= 0 ? 1 : goal;
    final exceeded = consumed > safeGoal;
    final ratio = (consumed / safeGoal).clamp(0.0, 1.0);
    final ringColor = exceeded ? colors.danger : color;
    final preferred = FluidScale.of(context).between(68, 92);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Never wider than the slot it is given, less a gap, so three rings
        // fit side by side without touching in a narrow pane beside a hinge.
        final size = constraints.hasBoundedWidth
            ? math.min(preferred, constraints.maxWidth - _gap)
            : preferred;
        return _build(context, size, ringColor, exceeded, ratio);
      },
    );
  }

  Widget _build(
    BuildContext context,
    double size,
    Color ringColor,
    bool exceeded,
    double ratio,
  ) {
    final colors = context.colors;
    return Semantics(
      container: true,
      label:
          '$label ${consumed.round()} of $goal$unit'
          '${exceeded ? ', over goal' : ''}',
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: ratio),
              duration: AppMotion.duration(context, AppMotion.playful),
              curve: AppMotion.spring,
              builder: (context, value, child) => SizedBox(
                width: size,
                height: size,
                child: CustomPaint(
                  painter: RingPainter(
                    progress: value,
                    color: ringColor,
                    trackColor: colors.border,
                    strokeWidth: size * 0.1,
                  ),
                  child: child,
                ),
              ),
              child: Center(
                child: AnimatedCount(
                  value: consumed,
                  format: (shown) => '${shown.round()}',
                  style: TextStyle(
                    fontSize: size * 0.27,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: exceeded ? colors.danger : colors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            Text(
              exceeded ? 'over $goal$unit' : 'of $goal$unit',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: exceeded ? colors.danger : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
