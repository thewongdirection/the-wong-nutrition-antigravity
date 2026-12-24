import 'package:material_ui/material_ui.dart';

import '../../theme/app_motion.dart';

/// A number that counts up to [value], and on to each new value after that.
///
/// Screen readers are given the final value only, never the steps between.
/// With reduce-motion on, the number changes at once.
class AnimatedCount extends StatelessWidget {
  const AnimatedCount({
    super.key,
    required this.value,
    required this.format,
    this.style,
    this.duration = AppMotion.long,
  });

  final double value;

  /// Turns a number into the text to show, for example with separators.
  final String Function(double value) format;

  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: format(value),
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        // `begin` applies to the first count only; later changes continue
        // from the value last shown.
        tween: Tween<double>(begin: 0, end: value),
        duration: AppMotion.duration(context, duration),
        curve: AppMotion.decelerate,
        builder: (context, shown, _) => Text(format(shown), style: style),
      ),
    );
  }
}
