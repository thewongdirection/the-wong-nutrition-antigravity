import 'package:material_ui/material_ui.dart';

import '../models/nutrition_models.dart';
import '../theme/app_haptics.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import 'macro_split_bar.dart';

/// One food in the Log screen's results: its name, a bar showing where its
/// energy comes from, its numbers, and a button that logs one serving.
///
/// Tapping the card opens the portion picker; the round button logs straight
/// away, pops, and briefly shows a tick.
class FoodResultCard extends StatefulWidget {
  const FoodResultCard({
    super.key,
    required this.item,
    required this.onOpen,
    required this.onQuickAdd,
  });

  final FoodItem item;
  final VoidCallback onOpen;
  final VoidCallback onQuickAdd;

  @override
  State<FoodResultCard> createState() => _FoodResultCardState();
}

class _FoodResultCardState extends State<FoodResultCard> {
  /// Counts quick adds, so each one replays the pop and the tick.
  int _adds = 0;

  void _quickAdd() {
    AppHaptics.confirm();
    setState(() => _adds++);
    widget.onQuickAdd();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final item = widget.item;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (item.nutriGrade.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.accentSoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item.nutriGrade,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: colors.accent,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    MacroSplitBar(
                      proteinG: item.proteinG,
                      carbsG: item.carbsG,
                      fatG: item.fatG,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${item.calories.round()} kcal',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: colors.accent,
                          ),
                        ),
                        _MacroTag(
                          color: colors.protein,
                          text: '${item.proteinG.round()}g P',
                        ),
                        _MacroTag(
                          color: colors.carbs,
                          text: '${item.carbsG.round()}g C',
                        ),
                        _MacroTag(
                          color: colors.fat,
                          text: '${item.fatG.round()}g F',
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${item.servingLabel} · ${item.source.label}',
                      style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Each add restarts the pop from slightly large back to rest.
              TweenAnimationBuilder<double>(
                key: ValueKey<int>(_adds),
                tween: Tween<double>(begin: _adds == 0 ? 1 : 1.25, end: 1),
                duration: AppMotion.duration(context, AppMotion.playful),
                curve: AppMotion.spring,
                builder: (context, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: IconButton.filled(
                  tooltip: 'Quick add ${item.name}',
                  onPressed: _quickAdd,
                  style: IconButton.styleFrom(
                    backgroundColor: colors.accent,
                    foregroundColor: colors.onAccent,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.add_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MacroTag extends StatelessWidget {
  const _MacroTag({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
        ),
      ],
    );
  }
}
