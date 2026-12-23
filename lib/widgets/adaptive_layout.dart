import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Material Design 3 canonical window width classes.
enum WindowSizeClass {
  /// Portrait phones and foldable outer cover screens (< 600dp).
  compact,

  /// Unfolded foldables, portrait tablets, and landscape phones (600dp - 839dp).
  medium,

  /// Landscape tablets, large unfolded foldables, and desktops (>= 840dp).
  expanded,
}

/// Captures current screen size class, orientation, and foldable hinge geometry.
class AdaptiveLayoutInfo {
  const AdaptiveLayoutInfo({
    required this.size,
    required this.sizeClass,
    required this.isLandscape,
    required this.hingeBounds,
    required this.isTabletopPosture,
  });

  factory AdaptiveLayoutInfo.of(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final width = size.width;
    final sizeClass = width >= 840
        ? WindowSizeClass.expanded
        : (width >= 600 ? WindowSizeClass.medium : WindowSizeClass.compact);

    Rect? verticalHinge;
    bool tabletop = false;
    for (final feature in mq.displayFeatures) {
      final isFoldOrHinge = feature.type == DisplayFeatureType.hinge ||
          feature.type == DisplayFeatureType.fold;
      if (!isFoldOrHinge) continue;

      final b = feature.bounds;
      if (b.height > b.width && b.left > 0 && b.right < size.width) {
        verticalHinge = b;
      } else if (b.width > b.height &&
          feature.state == DisplayFeatureState.postureHalfOpened) {
        tabletop = true;
      }
    }

    return AdaptiveLayoutInfo(
      size: size,
      sizeClass: sizeClass,
      isLandscape: size.width > size.height,
      hingeBounds: verticalHinge,
      isTabletopPosture: tabletop,
    );
  }

  final Size size;
  final WindowSizeClass sizeClass;
  final bool isLandscape;
  final Rect? hingeBounds;
  final bool isTabletopPosture;

  /// Show M3 NavigationRail starting at Medium width (>= 600dp).
  bool get useNavigationRail => sizeClass != WindowSizeClass.compact;

  /// Only expand the NavigationRail when ample horizontal width exists and no vertical hinge sits nearby.
  bool get useExtendedRail => size.width >= 1040 && hingeBounds == null;

  /// Approximate screen width occupied by the left NavigationRail (including 1dp border).
  double get railWidth {
    if (!useNavigationRail) return 0.0;
    return useExtendedRail ? 256.0 : 81.0;
  }

  /// Horizontal width available to the content canvas beside the NavigationRail.
  double get contentWidth => math.max(0.0, size.width - railWidth);

  /// Activate two-pane layout only when content has enough horizontal room for comfortable panes,
  /// or on an unfolded foldable with a vertical hinge/fold (>= 640dp total width).
  bool get useTwoPane =>
      (hingeBounds != null && size.width >= 640) || contentWidth >= 640;

  /// Gap reserved between left and right panes so content never sits on a foldable crease
  /// (including zero-width soft folds reported by Galaxy Z Fold / Pixel Fold).
  double get paneGap {
    if (hingeBounds != null) {
      return math.max(hingeBounds!.width, 24.0).clamp(24.0, 48.0);
    }
    return sizeClass == WindowSizeClass.expanded ? 20.0 : 16.0;
  }

  EdgeInsets get pagePadding {
    switch (sizeClass) {
      case WindowSizeClass.compact:
        return const EdgeInsets.fromLTRB(16, 12, 16, 104);
      case WindowSizeClass.medium:
        return const EdgeInsets.fromLTRB(20, 16, 20, 32);
      case WindowSizeClass.expanded:
        return const EdgeInsets.fromLTRB(28, 20, 28, 36);
    }
  }
}

/// Renders [primary] and [secondary] stacked on compact/narrow screens, or side-by-side
/// with exact physical foldable hinge alignment on unfolded foldables, landscape phones, and tablets.
class AdaptiveTwoPane extends StatelessWidget {
  const AdaptiveTwoPane({
    super.key,
    required this.info,
    required this.primary,
    required this.secondary,
    this.primaryFlex = 1,
    this.secondaryFlex = 1,
    this.verticalSpacing = 14,
    this.fillHeight = false,
  });

  final AdaptiveLayoutInfo info;
  final Widget primary;
  final Widget secondary;
  final int primaryFlex;
  final int secondaryFlex;
  final double verticalSpacing;
  final bool fillHeight;

  @override
  Widget build(BuildContext context) {
    if (!info.useTwoPane) {
      final stacked = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          primary,
          SizedBox(height: verticalSpacing),
          secondary,
        ],
      );
      if (info.useNavigationRail) {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: stacked,
          ),
        );
      }
      return stacked;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final gap = info.paneGap;
        final hinge = info.hingeBounds;

        // Align the inter-pane gap directly over the physical foldable crease/hinge
        // when the hinge falls cleanly inside this content canvas.
        if (hinge != null && maxWidth.isFinite) {
          final canvasWidth = math.min(info.contentWidth, 1120.0);
          final canvasLeft = info.railWidth +
              math.max(0.0, (info.contentWidth - canvasWidth) / 2.0);
          final contentLeft = canvasLeft + info.pagePadding.left;
          final hingeGapStart = hinge.center.dx - (gap / 2.0);
          final leftWidth = hingeGapStart - contentLeft;
          final rightWidth = maxWidth - leftWidth - gap;

          if (leftWidth >= 200.0 && rightWidth >= 200.0) {
            return Row(
              crossAxisAlignment:
                  fillHeight ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
              children: [
                SizedBox(width: leftWidth, child: primary),
                SizedBox(width: gap),
                SizedBox(width: rightWidth, child: secondary),
              ],
            );
          }
        }

        return Row(
          crossAxisAlignment:
              fillHeight ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
          children: [
            Expanded(flex: primaryFlex, child: primary),
            SizedBox(width: gap),
            Expanded(flex: secondaryFlex, child: secondary),
          ],
        );
      },
    );
  }
}
