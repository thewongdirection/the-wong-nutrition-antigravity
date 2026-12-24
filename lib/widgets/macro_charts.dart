import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../services/health/calorie_budget.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import 'motion/animated_count.dart';
import 'ring_painter.dart';

class CalorieRing extends StatelessWidget {
  const CalorieRing({
    super.key,
    required this.consumed,
    required this.goal,
    required this.periodLabel,
    this.burnedCredit = 0,
    this.size = 186,
  });

  final double consumed;

  /// The goal as saved. It is shown unchanged whatever was burned.
  final int goal;

  /// Calories burned by activity that add room to eat (see [CalorieBudget]).
  final double burnedCredit;
  final String periodLabel;
  final double size;

  /// Keeps the text clear of the ring's stroke.
  static const double _textInset = 22;

  @override
  Widget build(BuildContext context) {
    final budget = CalorieBudget.of(
      goal: goal,
      eaten: consumed,
      burned: burnedCredit,
      goalIncludesActivity: false,
    );
    final safeGoal = budget.goal;
    final ratio = budget.ratio.clamp(0.0, 1.0);
    final exceeded = budget.exceeded;
    final remaining = budget.left.round();
    final fmt = NumberFormat('#,###');

    final accentColor = exceeded ? context.colors.danger : context.colors.accent;
    final badgeBg = exceeded ? context.colors.dangerSoft : context.colors.accentSoft;

    return TweenAnimationBuilder<double>(
      // `begin` applies to the first sweep only; later changes continue from
      // wherever the ring currently is.
      tween: Tween<double>(begin: 0, end: ratio),
      duration: AppMotion.duration(context, AppMotion.playful),
      curve: AppMotion.spring,
      builder: (context, animatedValue, _) {
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: RingPainter(
              progress: animatedValue,
              color: accentColor,
              trackColor: context.colors.border,
            ),
            // Large system text is scaled down to stay inside the ring.
            child: Padding(
              padding: const EdgeInsets.all(_textInset),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedCount(
                      value: consumed,
                      format: (shown) => fmt.format(shown.round()),
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'of ${fmt.format(safeGoal)} kcal',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: context.colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        exceeded
                            ? '+${fmt.format(remaining.abs())} over · $periodLabel'
                            : '${fmt.format(remaining)} left · $periodLabel',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class MacroProgressRow extends StatelessWidget {
  const MacroProgressRow({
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

  @override
  Widget build(BuildContext context) {
    final safeGoal = goal <= 0 ? 1 : goal;
    final exceeded = consumed > safeGoal;
    final progress = (consumed / safeGoal).clamp(0.0, 1.0);
    final barColor = exceeded ? context.colors.danger : color;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: context.colors.textPrimary,
                      ),
                    ),
                  ),
                  if (exceeded) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: context.colors.dangerSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'OVER',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: context.colors.danger,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Shrinks to fit when the pane is narrow instead of overflowing.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  '${consumed.round()} / $goal$unit',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: exceeded ? context.colors.danger : context.colors.textSecondary,
                  ),
              ),
            ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: progress),
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, animated, _) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 7.5,
                color: context.colors.border,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: animated,
                  child: Container(
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class CalorieBarChart extends StatelessWidget {
  const CalorieBarChart({
    super.key,
    required this.points,
    required this.goalCalories,
  });

  final List<({String dateKey, String label, double calories, double proteinG})> points;
  final int goalCalories;

  static const double _labelFontSize = 11;

  @override
  Widget build(BuildContext context) {
    final maxVal = points.fold<double>(
      goalCalories.toDouble() * 1.15,
      (m, p) => math.max(m, p.calories * 1.1),
    );
    final goalRatio = (goalCalories / maxVal).clamp(0.0, 1.0);

    return SizedBox(
      height: 150,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // One line of label text at the current text size, under an 8 dp gap.
          final labelHeight =
              (MediaQuery.textScalerOf(context).scale(_labelFontSize) * 1.45).ceilToDouble();
          final chartHeight = constraints.maxHeight - 8 - labelHeight;
          final goalTop = chartHeight * (1 - goalRatio);
          return Stack(
            children: [
              Positioned(
                top: goalTop,
                left: 0,
                right: 0,
                child: CustomPaint(
                  size: Size(constraints.maxWidth, 1),
                  painter: _DashedLinePainter(color: context.colors.textMuted),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (int i = 0; i < points.length; i++)
                    Expanded(
                      child: Tooltip(
                        message:
                            '${points[i].dateKey}: ${points[i].calories.round()} kcal',
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 350),
                              curve: Curves.easeOutCubic,
                              width: points.length <= 7 ? 20 : 8,
                              height: math.max(
                                4,
                                chartHeight * (points[i].calories / maxVal).clamp(0.0, 1.0),
                              ),
                              decoration: BoxDecoration(
                                color: points[i].calories > goalCalories
                                    ? context.colors.danger
                                    : context.colors.accent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            const SizedBox(height: 8),
                            // In the 30-day view a column is narrower than its
                            // label, so the label may spill sideways, not wrap.
                            SizedBox(
                              height: labelHeight,
                              child: OverflowBox(
                                maxWidth: double.infinity,
                                child: Text(
                                  points.length <= 7 || i % 5 == 0 || i == points.length - 1
                                      ? points[i].label
                                      : '',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                    fontSize: _labelFontSize,
                                    color: context.colors.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  _DashedLinePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(math.min(x + 5, size.width), 0), paint);
      x += 9;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

class WeightSparklineChart extends StatelessWidget {
  const WeightSparklineChart({super.key, required this.weights});

  final List<({String label, double value})> weights;

  @override
  Widget build(BuildContext context) {
    if (weights.isEmpty) {
      return SizedBox(
        height: 86,
        child: Center(
          child: Text(
            'Sync Health Connect / Apple Health or log weight to see trend',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colors.textSecondary, fontSize: 12.5),
          ),
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: 92,
          child: CustomPaint(
            size: const Size(double.infinity, 92),
            painter: _SparklinePainter(
              weights.map((e) => e.value).toList(),
              lineColor: context.colors.protein,
              gridColor: context.colors.border,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              weights.first.label,
              style: TextStyle(fontSize: 11, color: context.colors.textSecondary),
            ),
            if (weights.length > 1)
              Text(
                weights.last.label,
                style: TextStyle(fontSize: 11, color: context.colors.textSecondary),
              ),
          ],
        ),
      ],
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter(
    this.values, {
    required this.lineColor,
    required this.gridColor,
  });
  final List<double> values;
  final Color lineColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final minV = values.reduce(math.min) - 0.5;
    final maxV = values.reduce(math.max) + 0.5;
    final span = math.max(0.5, maxV - minV);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (int i = 1; i <= 3; i++) {
      final y = size.height * (i / 4);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final pts = <Offset>[];
    for (int i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? size.width / 2
          : (i / (values.length - 1)) * (size.width - 16) + 8;
      final norm = (values[i] - minV) / span;
      final y = size.height - 14 - norm * (size.height - 28);
      pts.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      final prev = pts[i - 1];
      final curr = pts[i];
      final ctrlX = (prev.dx + curr.dx) / 2;
      linePath.cubicTo(ctrlX, prev.dy, ctrlX, curr.dy, curr.dx, curr.dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(pts.first.dx, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.28),
          lineColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(linePath, strokePaint);

    final dotPaint = Paint()..color = lineColor;
    canvas.drawCircle(pts.last, 4.8, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    if (oldDelegate.lineColor != lineColor ||
        oldDelegate.gridColor != gridColor) {
      return true;
    }
    if (oldDelegate.values.length != values.length) return true;
    for (int i = 0; i < values.length; i++) {
      if (oldDelegate.values[i] != values[i]) return true;
    }
    return false;
  }
}
