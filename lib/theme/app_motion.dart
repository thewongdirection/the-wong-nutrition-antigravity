import 'package:material_ui/material_ui.dart';

/// Shared motion tokens, so every screen moves with the same timing and feel.
///
/// Durations and curves follow the Material 3 motion scale. Every helper
/// honours the platform's reduce-motion setting.
class AppMotion {
  AppMotion._();

  /// Small state changes: chips, toggles, icon swaps.
  static const Duration short = Duration(milliseconds: 160);

  /// Content moving within a screen: tab changes, list updates.
  static const Duration medium = Duration(milliseconds: 280);

  /// Large or data-carrying motion: rings, charts, sheets.
  static const Duration long = Duration(milliseconds: 520);

  /// Delay between neighbouring items that enter one after another.
  static const Duration staggerStep = Duration(milliseconds: 45);

  /// At most this many items are staggered; later ones enter together.
  static const int maxStaggeredItems = 8;

  /// Default easing for content entering or changing on screen.
  static const Curve emphasized = Curves.easeInOutCubicEmphasized;

  /// Easing for content coming to rest.
  static const Curve decelerate = Curves.easeOutCubic;

  /// Easing for content leaving the screen.
  static const Curve accelerate = Curves.easeInCubic;

  /// True when the person asked the system for less motion.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [duration], or zero when motion is reduced.
  static Duration duration(BuildContext context, Duration duration) =>
      reduced(context) ? Duration.zero : duration;
}
