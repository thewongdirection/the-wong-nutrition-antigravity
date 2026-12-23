import 'package:material_ui/material_ui.dart';

import '../../theme/app_motion.dart';

/// Swaps between sibling destinations with a slide and fade along [axis].
///
/// Moving to a higher [index] brings the new content in from the trailing
/// side; moving to a lower one brings it in from the leading side, so the
/// motion matches the direction of travel in the navigation bar or rail.
/// With reduce-motion on, the content simply cross-fades.
class SharedAxisSwitcher extends StatefulWidget {
  const SharedAxisSwitcher({
    super.key,
    required this.index,
    required this.child,
    this.axis = Axis.horizontal,
  });

  /// Position of the current destination among its siblings.
  final int index;

  /// Content for the current destination.
  final Widget child;

  /// Direction the content travels in.
  final Axis axis;

  /// Share of the available size that content travels while it fades.
  static const double travel = 0.06;

  @override
  State<SharedAxisSwitcher> createState() => _SharedAxisSwitcherState();
}

class _SharedAxisSwitcherState extends State<SharedAxisSwitcher> {
  bool _forward = true;

  @override
  void didUpdateWidget(SharedAxisSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _forward = widget.index > oldWidget.index;
    }
  }

  Offset _offset(double amount) =>
      widget.axis == Axis.horizontal ? Offset(amount, 0) : Offset(0, amount);

  @override
  Widget build(BuildContext context) {
    final reduced = AppMotion.reduced(context);
    final currentKey = ValueKey<int>(widget.index);
    final direction = _forward ? 1.0 : -1.0;

    return AnimatedSwitcher(
      duration: reduced ? AppMotion.short : AppMotion.medium,
      switchInCurve: AppMotion.decelerate,
      switchOutCurve: AppMotion.accelerate,
      transitionBuilder: (child, animation) {
        final fade = FadeTransition(opacity: animation, child: child);
        if (reduced) return fade;

        // The incoming child enters from the direction of travel; the outgoing
        // child (whose animation runs in reverse) leaves the opposite way.
        final isIncoming = child.key == currentKey;
        final start = _offset(
          SharedAxisSwitcher.travel * direction * (isIncoming ? 1 : -1),
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: start,
            end: Offset.zero,
          ).animate(animation),
          child: fade,
        );
      },
      child: KeyedSubtree(key: currentKey, child: widget.child),
    );
  }
}
