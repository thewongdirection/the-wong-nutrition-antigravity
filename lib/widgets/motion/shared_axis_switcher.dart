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

class _SharedAxisSwitcherState extends State<SharedAxisSwitcher> with TickerProviderStateMixin {
  /// Destinations on screen in paint order: the current one last, any that
  /// are still leaving before it. A destination has at most one entry, so
  /// returning to one that is still leaving turns that same entry around
  /// instead of building its content (and any GlobalKey in it) a second time.
  final List<_Destination> _destinations = [];
  bool _forward = true;

  @override
  void initState() {
    super.initState();
    _destinations.add(_newDestination(initialValue: 1));
  }

  @override
  void didUpdateWidget(SharedAxisSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) {
      _destinations.last.child = widget.child;
      return;
    }
    _forward = widget.index > oldWidget.index;
    final duration = AppMotion.reduced(context) ? AppMotion.short : AppMotion.medium;

    final leaving = _destinations.last;
    leaving.controller
      ..duration = duration
      ..reverse();

    final returning = _destinations.where((d) => d.index == widget.index).firstOrNull;
    final entering = returning ?? _newDestination(initialValue: 0);
    _destinations
      ..remove(entering)
      ..add(entering);
    entering
      ..child = widget.child
      ..controller.duration = duration
      ..controller.forward();
  }

  _Destination _newDestination({required double initialValue}) {
    final controller = AnimationController(vsync: this, value: initialValue);
    final destination = _Destination(widget.index, controller, widget.child);
    controller.addStatusListener((status) {
      if (status != AnimationStatus.dismissed || !mounted) return;
      setState(() => _destinations.remove(destination));
      controller.dispose();
    });
    return destination;
  }

  @override
  void dispose() {
    for (final destination in _destinations) {
      destination.controller.dispose();
    }
    super.dispose();
  }

  Offset _offset(double amount) =>
      widget.axis == Axis.horizontal ? Offset(amount, 0) : Offset(0, amount);

  Widget _buildDestination(_Destination destination, {required bool reduced}) {
    final isCurrent = identical(destination, _destinations.last);
    final fade = FadeTransition(
      opacity: destination.animation,
      child: IgnorePointer(ignoring: !isCurrent, child: destination.child),
    );
    if (reduced) return KeyedSubtree(key: ValueKey<int>(destination.index), child: fade);

    // The current destination enters from the direction of travel; one that
    // is leaving (its animation runs in reverse) goes the opposite way.
    final direction = _forward ? 1.0 : -1.0;
    final start = _offset(SharedAxisSwitcher.travel * direction * (isCurrent ? 1 : -1));
    return SlideTransition(
      key: ValueKey<int>(destination.index),
      position: Tween<Offset>(begin: start, end: Offset.zero).animate(destination.animation),
      child: fade,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduced = AppMotion.reduced(context);
    return Stack(
      alignment: Alignment.center,
      children: [
        for (final destination in _destinations) _buildDestination(destination, reduced: reduced),
      ],
    );
  }
}

/// One destination's content and the animation that fades it in and out.
class _Destination {
  _Destination(this.index, this.controller, this.child)
      : animation = CurvedAnimation(
          parent: controller,
          curve: AppMotion.decelerate,
          reverseCurve: AppMotion.accelerate,
        );

  final int index;
  final AnimationController controller;
  final Animation<double> animation;
  Widget child;
}
