import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Sizes that grow smoothly with the available width.
///
/// Breakpoints decide structure (bar or rail, one pane or two). This class
/// decides size, so type, spacing and graphics stretch continuously between a
/// foldable's cover screen and a tablet instead of jumping at a breakpoint.
@immutable
class FluidScale {
  const FluidScale._(this.t);

  /// Width at which every size is at its minimum (a foldable's cover screen).
  static const double minWidth = 340;

  /// Width at which every size reaches its maximum (the content canvas cap).
  static const double maxWidth = 1120;

  /// Scale for a given content width in logical pixels.
  factory FluidScale.forWidth(double width) {
    final safeWidth = width.isFinite ? width : minWidth;
    final t = ((safeWidth - minWidth) / (maxWidth - minWidth)).clamp(0.0, 1.0);
    return FluidScale._(t);
  }

  /// Scale for the window that [context] is in.
  factory FluidScale.of(BuildContext context) =>
      FluidScale.forWidth(MediaQuery.sizeOf(context).width);

  /// Position between the minimum (0) and maximum (1) width.
  final double t;

  /// A size between [min] and [max] for the current width.
  double between(double min, double max) => lerpDouble(min, max, t)!;

  /// Horizontal padding at the edge of a page.
  double get pagePadding => between(16, 28);

  /// Space between neighbouring cards.
  double get gap => between(12, 20);

  /// Corner radius of cards.
  double get cardRadius => between(18, 26);

  /// Diameter of the main progress graphic on the Today screen.
  double get heroSize => between(176, 248);

  /// Font size of the largest number on a screen.
  double get displayNumber => between(30, 44);
}
