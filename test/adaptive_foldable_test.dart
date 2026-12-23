import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/main.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/widgets/adaptive_layout.dart';

void main() {
  Future<void> visitAllTabs(WidgetTester tester) async {
    // Tab 0: Today
    expect(find.text('The Wong Nutrition'), findsOneWidget);

    // Tab 1: Log
    await tester.tap(find.text('Log').last);
    await tester.pumpAndSettle();
    expect(find.text('Log Meal'), findsOneWidget);

    // Tab 2: Insights
    await tester.tap(find.text('Insights').last);
    await tester.pumpAndSettle();
    expect(find.text('Daily Calories'), findsOneWidget);
    expect(find.text('Weekly Macro Targets'), findsOneWidget);

    // Tab 3: Profile
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    expect(find.text('Profile & Goals'), findsOneWidget);
    expect(find.text('AI Connection (Claude & MCP)'), findsOneWidget);
  }

  NutritionStore buildSeededStore() {
    final store = NutritionStore(enableFirebase: false);
    store.saveProfile(
      UserProfile.defaults().copyWith(
        dailyCalorieGoal: 2200,
        weeklyCalorieGoal: 15400,
      ),
    );
    return store;
  }

  testWidgets('Foldable cover screen portrait (340x800) uses NavigationBar and renders all tabs cleanly', (tester) async {
    tester.view.physicalSize = const Size(340, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = buildSeededStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    await visitAllTabs(tester);
  });

  testWidgets('Medium landscape phone (660x360) uses NavigationRail with spacious single-column content', (tester) async {
    tester.view.physicalSize = const Size(660, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = buildSeededStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    final ctx = tester.element(find.byType(NavigationRail));
    final info = AdaptiveLayoutInfo.of(ctx);
    expect(info.sizeClass, WindowSizeClass.medium);
    expect(info.useNavigationRail, isTrue);
    expect(info.useExtendedRail, isFalse);
    expect(info.useTwoPane, isFalse);

    await visitAllTabs(tester);
  });

  testWidgets('Wide phone landscape (800x360) adapts to NavigationRail, scrollable Quick Log sheet, and 2-pane layout', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = buildSeededStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isFalse);
    expect(find.byType(NavigationBar), findsNothing);

    // Verify Quick Log modal sheet scrolls cleanly on short 360dp landscape viewport
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Quick Log'), findsOneWidget);
    final waterTile = find.text('Add 250 ml Water');
    await tester.ensureVisible(waterTile);
    await tester.pumpAndSettle();
    await tester.tap(waterTile);
    await tester.pumpAndSettle();
    expect(store.selectedDayWaterMl, 250);

    await visitAllTabs(tester);
  });

  testWidgets('Unfolded foldable with vertical hinge (720x840) aligns panes around physical hinge', (tester) async {
    tester.view.physicalSize = const Size(720, 840);
    tester.view.devicePixelRatio = 1.0;
    tester.view.displayFeatures = const [
      DisplayFeature(
        bounds: Rect.fromLTWH(346, 0, 28, 840),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      ),
    ];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetDisplayFeatures);

    final store = buildSeededStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    final ctx = tester.element(find.byType(NavigationRail));
    final captured = AdaptiveLayoutInfo.of(ctx);

    expect(captured.sizeClass, WindowSizeClass.medium);
    expect(captured.useTwoPane, isTrue);
    expect(captured.useExtendedRail, isFalse);
    expect(captured.hingeBounds, const Rect.fromLTWH(346, 0, 28, 840));
    expect(captured.paneGap, 28.0);
    expect(captured.isTabletopPosture, isFalse);

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isFalse);
    expect(find.byType(AdaptiveTwoPane), findsOneWidget);

    await visitAllTabs(tester);
  });

  testWidgets('Soft-fold Galaxy Z Fold / Pixel Fold (840x880, width=0 fold) reserves 24dp crease buffer and keeps collapsed rail', (tester) async {
    tester.view.physicalSize = const Size(840, 880);
    tester.view.devicePixelRatio = 1.0;
    tester.view.displayFeatures = const [
      DisplayFeature(
        bounds: Rect.fromLTWH(420, 0, 0, 880),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureFlat,
      ),
    ];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetDisplayFeatures);

    final store = buildSeededStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    final ctx = tester.element(find.byType(NavigationRail));
    final captured = AdaptiveLayoutInfo.of(ctx);

    expect(captured.useTwoPane, isTrue);
    expect(captured.useExtendedRail, isFalse);
    expect(captured.paneGap, 24.0);

    await visitAllTabs(tester);
  });

  testWidgets('Live fold/unfold resize transition (340x800 -> 720x840) preserves active state', (tester) async {
    tester.view.physicalSize = const Size(340, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetDisplayFeatures);

    final store = buildSeededStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    // Navigate to Insights on folded cover screen
    await tester.tap(find.text('Insights').last);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Daily Calories'), findsOneWidget);

    // Unfold device live into dual-pane hinge mode
    tester.view.physicalSize = const Size(720, 840);
    tester.view.displayFeatures = const [
      DisplayFeature(
        bounds: Rect.fromLTWH(346, 0, 28, 840),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      ),
    ];
    await tester.pumpAndSettle();

    // Verify seamless switch to NavigationRail while remaining on Insights tab
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Daily Calories'), findsOneWidget);
    expect(find.text('Weekly Macro Targets'), findsOneWidget);
  });

  testWidgets('Half-opened foldable tabletop posture renders cleanly and is detected by AdaptiveLayoutInfo', (tester) async {
    tester.view.physicalSize = const Size(760, 720);
    tester.view.devicePixelRatio = 1.0;
    tester.view.displayFeatures = const [
      DisplayFeature(
        bounds: Rect.fromLTWH(0, 350, 760, 20),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureHalfOpened,
      ),
    ];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetDisplayFeatures);

    final store = buildSeededStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    final ctx = tester.element(find.byType(NavigationRail));
    final captured = AdaptiveLayoutInfo.of(ctx);

    expect(captured.isTabletopPosture, isTrue);
    expect(captured.isLandscape, isTrue);
    expect(find.text('The Wong Nutrition'), findsOneWidget);
  });

  testWidgets('Tablet / Desktop expanded viewport (1280x800) uses extended NavigationRail and 2-pane layouts', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = buildSeededStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isTrue);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Quick Log'), findsOneWidget);

    await visitAllTabs(tester);
  });
}
