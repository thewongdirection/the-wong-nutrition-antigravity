import 'package:material_ui/material_ui.dart';

import '../../theme/app_motion.dart';

/// Fades and lifts [child] into place the first time it is built.
///
/// Give neighbouring items increasing [index] values to have them arrive one
/// after another. With reduce-motion on, the child is shown at once.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
    this.rise = 14,
  });

  /// Position in the entrance order, starting at 0.
  final int index;

  final Widget child;

  /// Distance in logical pixels that the child travels upward as it arrives.
  final double rise;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final steps = widget.index.clamp(0, AppMotion.maxStaggeredItems);
    final delay = AppMotion.staggerStep * steps;
    final total = delay + AppMotion.medium;
    _controller = AnimationController(vsync: this, duration: total);
    // The wait is part of the animation itself, so no timer is left pending.
    _progress = CurvedAnimation(
      parent: _controller,
      curve: Interval(
        delay.inMicroseconds / total.inMicroseconds,
        1,
        curve: AppMotion.decelerate,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AppMotion.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _progress,
      child: widget.child,
      builder: (context, child) {
        final value = _progress.value;
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, widget.rise * (1 - value)),
            child: child,
          ),
        );
      },
    );
  }
}
