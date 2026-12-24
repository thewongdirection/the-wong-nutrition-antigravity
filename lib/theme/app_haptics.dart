import 'package:flutter/services.dart';

/// The app's small set of haptic taps, so the same action feels the same on
/// every screen. Both Android and iOS map these to their system haptics, and
/// both honour the person's system setting for touch feedback.
class AppHaptics {
  AppHaptics._();

  /// A choice changed: a tab, a chip, a segmented control.
  static Future<void> selection() => HapticFeedback.selectionClick();

  /// Something was added or logged.
  static Future<void> confirm() => HapticFeedback.lightImpact();
}
