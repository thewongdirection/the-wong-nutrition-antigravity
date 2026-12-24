import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_theme.dart';

/// A thin bar split into protein, carbs and fat by the energy each gives.
///
/// It shows the make-up of a food at a glance: 4 kcal per gram for protein
/// and carbs, 9 for fat. A food with no macros shows an empty track.
class MacroSplitBar extends StatelessWidget {
  const MacroSplitBar({
    super.key,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    this.height = 6,
  });

  final double proteinG;
  final double carbsG;
  final double fatG;
  final double height;

  /// Each macro's share of the food's energy, in the order protein, carbs,
  /// fat. The shares add up to 1, or are all 0 when there is no energy.
  static List<double> shares({
    required double proteinG,
    required double carbsG,
    required double fatG,
  }) {
    double clean(double grams) => grams.isFinite && grams > 0 ? grams : 0;
    final energy = [clean(proteinG) * 4, clean(carbsG) * 4, clean(fatG) * 9];
    final total = energy.fold<double>(0, (sum, e) => sum + e);
    if (total <= 0) return const [0, 0, 0];
    return [for (final e in energy) e / total];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final parts = shares(proteinG: proteinG, carbsG: carbsG, fatG: fatG);
    final segmentColors = [colors.protein, colors.carbs, colors.fat];

    return Semantics(
      label:
          'Energy from protein ${(parts[0] * 100).round()}%, '
          'carbs ${(parts[1] * 100).round()}%, '
          'fat ${(parts[2] * 100).round()}%',
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: AppMotion.duration(context, AppMotion.long),
        curve: AppMotion.decelerate,
        builder: (context, grow, _) => ClipRRect(
          borderRadius: BorderRadius.circular(height),
          child: SizedBox(
            height: height,
            child: ColoredBox(
              color: colors.border,
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: grow,
                child: Row(
                  // The segments have no child, so they must be stretched to
                  // the bar's height to be visible.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < parts.length; i++)
                      if (parts[i] > 0)
                        Expanded(
                          flex: (parts[i] * 1000).round().clamp(1, 1000),
                          child: ColoredBox(color: segmentColors[i]),
                        ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
