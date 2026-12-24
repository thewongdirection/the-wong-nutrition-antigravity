// Navigation shell and adaptive layout rules (docs/ARCHITECTURE.md section 2
// and the breakpoint table in docs/STORYBOARD.md). Sizes are in dp.
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/widgets/adaptive_layout.dart';

import 'support.dart';

/// Reads the layout rules for a window of [size] with [features].
Future<AdaptiveLayoutInfo> _info(
  WidgetTester tester,
  Size size, {
  List<DisplayFeature> features = const [],
}) async {
  late AdaptiveLayoutInfo info;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size, displayFeatures: features),
      child: Builder(
        builder: (context) {
          info = AdaptiveLayoutInfo.of(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return info;
}

DisplayFeature _feature(
  Rect bounds, {
  DisplayFeatureType type = DisplayFeatureType.hinge,
  DisplayFeatureState state = DisplayFeatureState.postureFlat,
}) => DisplayFeature(bounds: bounds, type: type, state: state);

Future<NutritionStore> _seeded() async {
  final store = localStore();
  addTearDown(store.dispose);
  await store.logFood(food: sampleFood(name: 'Seed Dish'), mealType: MealType.lunch);
  await store.addWater(500);
  return store;
}

void main() {
  group('window size class', () {
    testWidgets('compact below 600, medium from 600, expanded from 840', (tester) async {
      Future<WindowSizeClass> at(double w) async =>
          (await _info(tester, Size(w, 800))).sizeClass;
      expect(await at(1), WindowSizeClass.compact);
      expect(await at(320), WindowSizeClass.compact);
      expect(await at(599.9), WindowSizeClass.compact);
      expect(await at(600), WindowSizeClass.medium);
      expect(await at(839.9), WindowSizeClass.medium);
      expect(await at(840), WindowSizeClass.expanded);
      expect(await at(4000), WindowSizeClass.expanded);
    });

    testWidgets('the rail starts at 600 and is extended from 1040 without a hinge', (
      tester,
    ) async {
      final compact = await _info(tester, const Size(599, 800));
      expect(compact.useNavigationRail, isFalse);
      expect(compact.railWidth, 0);

      final medium = await _info(tester, const Size(600, 800));
      expect(medium.useNavigationRail, isTrue);
      expect(medium.useExtendedRail, isFalse);
      expect(medium.railWidth, 81);

      expect((await _info(tester, const Size(1039, 800))).useExtendedRail, isFalse);
      final wide = await _info(tester, const Size(1040, 800));
      expect(wide.useExtendedRail, isTrue);
      expect(wide.railWidth, 256);
    });

    testWidgets('content width is the window less the rail, never negative', (tester) async {
      expect((await _info(tester, const Size(500, 800))).contentWidth, 500);
      expect((await _info(tester, const Size(700, 800))).contentWidth, 619);
      expect((await _info(tester, const Size(1280, 800))).contentWidth, 1024);
      expect((await _info(tester, Size.zero)).contentWidth, 0);
    });

    testWidgets('two panes need 640 dp of content, or a vertical hinge on a 640 dp window', (
      tester,
    ) async {
      // 720 wide: 720 - 81 = 639 of content, one short.
      expect((await _info(tester, const Size(720, 800))).useTwoPane, isFalse);
      expect((await _info(tester, const Size(721, 800))).useTwoPane, isTrue);
      // The documented example: a 660 x 360 landscape phone stays one pane.
      expect((await _info(tester, const Size(660, 360))).useTwoPane, isFalse);
      // A compact window never has two panes.
      expect((await _info(tester, const Size(599, 800))).useTwoPane, isFalse);

      final hinge = [_feature(const Rect.fromLTWH(346, 0, 28, 840))];
      expect((await _info(tester, const Size(720, 840), features: hinge)).useTwoPane, isTrue);
      final narrowHinge = [_feature(const Rect.fromLTWH(300, 0, 28, 840))];
      expect(
        (await _info(tester, const Size(639, 840), features: narrowHinge)).useTwoPane,
        isFalse,
      );
    });

    testWidgets('landscape means wider than tall; a square is not landscape', (tester) async {
      expect((await _info(tester, const Size(800, 400))).isLandscape, isTrue);
      expect((await _info(tester, const Size(400, 800))).isLandscape, isFalse);
      expect((await _info(tester, const Size(600, 600))).isLandscape, isFalse);
    });

    testWidgets('page padding grows with the size class', (tester) async {
      expect(
        (await _info(tester, const Size(400, 800))).pagePadding,
        const EdgeInsets.fromLTRB(16, 12, 16, 104),
      );
      expect(
        (await _info(tester, const Size(700, 800))).pagePadding,
        const EdgeInsets.fromLTRB(20, 16, 20, 32),
      );
      expect(
        (await _info(tester, const Size(1000, 800))).pagePadding,
        const EdgeInsets.fromLTRB(28, 20, 28, 36),
      );
    });
  });

  group('hinges and folds', () {
    testWidgets('a vertical hinge inside the window is recorded', (tester) async {
      const bounds = Rect.fromLTWH(346, 0, 28, 840);
      final info = await _info(tester, const Size(720, 840), features: [_feature(bounds)]);
      expect(info.hingeBounds, bounds);
      expect(info.isTabletopPosture, isFalse);
    });

    testWidgets('a vertical feature touching either edge is not a hinge', (tester) async {
      for (final bounds in [
        const Rect.fromLTWH(0, 0, 28, 840),
        const Rect.fromLTWH(692, 0, 28, 840),
      ]) {
        final info = await _info(tester, const Size(720, 840), features: [_feature(bounds)]);
        expect(info.hingeBounds, isNull, reason: '$bounds');
      }
    });

    testWidgets('a camera cutout is ignored', (tester) async {
      final info = await _info(
        tester,
        const Size(720, 840),
        features: [
          _feature(
            const Rect.fromLTWH(340, 0, 40, 60),
            type: DisplayFeatureType.cutout,
            state: DisplayFeatureState.unknown,
          ),
        ],
      );
      expect(info.hingeBounds, isNull);
      expect(info.isTabletopPosture, isFalse);
    });

    testWidgets('a horizontal fold is tabletop only when half opened', (tester) async {
      const bounds = Rect.fromLTWH(0, 360, 760, 0);
      final flat = await _info(
        tester,
        const Size(760, 720),
        features: [_feature(bounds, type: DisplayFeatureType.fold)],
      );
      expect(flat.isTabletopPosture, isFalse);
      final half = await _info(
        tester,
        const Size(760, 720),
        features: [
          _feature(
            bounds,
            type: DisplayFeatureType.fold,
            state: DisplayFeatureState.postureHalfOpened,
          ),
        ],
      );
      expect(half.isTabletopPosture, isTrue);
      expect(half.hingeBounds, isNull);
    });

    testWidgets('a hinge keeps the rail collapsed even on a very wide window', (tester) async {
      final info = await _info(
        tester,
        const Size(1400, 900),
        features: [_feature(const Rect.fromLTWH(690, 0, 20, 900))],
      );
      expect(info.useExtendedRail, isFalse);
      expect(info.railWidth, 81);
    });

    testWidgets('the gap over a hinge is at least 24 and at most 48 dp', (tester) async {
      Future<double> gap(double hingeWidth) async => (await _info(
        tester,
        const Size(840, 880),
        features: [
          _feature(
            Rect.fromLTWH(420 - hingeWidth / 2, 0, hingeWidth, 880),
            type: hingeWidth == 0 ? DisplayFeatureType.fold : DisplayFeatureType.hinge,
          ),
        ],
      )).paneGap;
      expect(await gap(0), 24);
      expect(await gap(10), 24);
      expect(await gap(24), 24);
      expect(await gap(28), 28);
      expect(await gap(48), 48);
      expect(await gap(90), 48);
    });

    testWidgets('without a hinge the gap is 16 dp at medium and 20 dp at expanded', (
      tester,
    ) async {
      expect((await _info(tester, const Size(700, 800))).paneGap, 16);
      expect((await _info(tester, const Size(900, 800))).paneGap, 20);
    });
  });

  group('AdaptiveTwoPane', () {
    Future<void> pumpPanes(
      WidgetTester tester,
      Size size, {
      List<DisplayFeature> features = const [],
    }) async {
      setWindow(tester, size);
      tester.view.displayFeatures = features;
      addTearDown(tester.view.resetDisplayFeatures);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final info = AdaptiveLayoutInfo.of(context);
              return Scaffold(
                body: SingleChildScrollView(
                  child: AdaptiveTwoPane(
                    info: info,
                    primaryFlex: 1,
                    secondaryFlex: 3,
                    primary: const SizedBox(key: Key('p'), height: 50),
                    secondary: const SizedBox(key: Key('s'), height: 50),
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    testWidgets('stacks the panes on a phone', (tester) async {
      await pumpPanes(tester, const Size(400, 800));
      final p = tester.getRect(find.byKey(const Key('p')));
      final s = tester.getRect(find.byKey(const Key('s')));
      expect(s.top, greaterThan(p.bottom));
      expect(p.width, 400);
    });

    testWidgets('stacked panes are centred and capped at 640 dp beside a rail', (tester) async {
      await pumpPanes(tester, const Size(700, 800));
      final p = tester.getRect(find.byKey(const Key('p')));
      expect(p.width, 640);
      expect(p.center.dx, closeTo(350, 0.5));
    });

    testWidgets('side by side, the panes share the width by their flex', (tester) async {
      await pumpPanes(tester, const Size(1000, 800));
      final p = tester.getRect(find.byKey(const Key('p')));
      final s = tester.getRect(find.byKey(const Key('s')));
      expect(p.top, s.top);
      expect(s.left - p.right, 20);
      expect(s.width / p.width, closeTo(3, 0.01));
    });

    testWidgets('a hinge too close to an edge falls back to sharing by flex', (tester) async {
      // Hinge near the left: less than 200 dp would be left for the first pane.
      await pumpPanes(
        tester,
        const Size(900, 800),
        features: [_feature(const Rect.fromLTWH(150, 0, 20, 800))],
      );
      final p = tester.getRect(find.byKey(const Key('p')));
      final s = tester.getRect(find.byKey(const Key('s')));
      expect(p.top, s.top);
      expect(s.width / p.width, closeTo(3, 0.01));
      expect(tester.takeException(), isNull);
    });
  });

  group('navigation shell', () {
    testWidgets('phone: four destinations on a bottom bar, Today first', (tester) async {
      await pumpApp(tester, await _seeded());
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.destinations, hasLength(4));
      expect(bar.selectedIndex, 0);
      expect(bar.height, 68);
    });

    testWidgets('the add button shows on Today and Insights only', (tester) async {
      await pumpApp(tester, await _seeded());
      expect(find.byType(FloatingActionButton), findsOneWidget);
      await openTab(tester, 'Log');
      expect(find.byType(FloatingActionButton), findsNothing);
      await openTab(tester, 'Insights');
      expect(find.byType(FloatingActionButton), findsOneWidget);
      await openTab(tester, 'Profile');
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('each tab shows its own screen', (tester) async {
      await pumpApp(tester, await _seeded());
      await openTab(tester, 'Log');
      expect(find.text('Log Meal'), findsOneWidget);
      await openTab(tester, 'Insights');
      expect(find.text('Daily Calories'), findsOneWidget);
      await openTab(tester, 'Profile');
      expect(find.text('Profile & Goals'), findsOneWidget);
      await openTab(tester, 'Today');
      expect(find.text("Today's Meals"), findsOneWidget);
    });

    testWidgets('tapping the open tab again changes nothing', (tester) async {
      await pumpApp(tester, await _seeded());
      await openTab(tester, 'Today');
      await openTab(tester, 'Today');
      expect(find.text("Today's Meals"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('forty tab changes in a row end on the last tab tapped', (tester) async {
      await pumpApp(tester, await _seeded());
      const order = ['Log', 'Insights', 'Profile', 'Today'];
      for (var i = 0; i < 40; i++) {
        await tester.tap(
          find.descendant(of: find.byType(NavigationBar), matching: find.text(order[i % 4])),
        );
        // Long enough for one tab transition (280 ms) to finish.
        await tester.pump(const Duration(milliseconds: 320));
        expect(tester.takeException(), isNull, reason: 'change $i to ${order[i % 4]}');
      }
      await openTab(tester, 'Insights');
      expect(find.text('Daily Calories'), findsOneWidget);
      expect(find.text("Today's Meals"), findsNothing);
    });

    testWidgets('the Quick Log sheet lists its four actions', (tester) async {
      await pumpApp(tester, await _seeded());
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      for (final t in [
        'Quick Log',
        'Scan Barcode',
        'Log Meal by Photo',
        'Search SG FoodID & Global Foods',
        'Add 250 ml Water',
      ]) {
        expect(find.text(t), findsOneWidget);
      }
      await tester.tap(find.text('Search SG FoodID & Global Foods'));
      await tester.pumpAndSettle();
      expect(find.text('Log Meal'), findsOneWidget);
      expect(find.text('Quick Log'), findsNothing);
    });

    testWidgets('a double tap on the add button opens one sheet', (tester) async {
      await pumpApp(tester, await _seeded());
      final fab = tester.getCenter(find.byType(FloatingActionButton));
      await tester.tapAt(fab);
      await tester.tapAt(fab);
      await tester.pumpAndSettle();
      expect(find.text('Quick Log'), findsOneWidget);
    });

    testWidgets('medium window: a collapsed rail with labels and its own add button', (
      tester,
    ) async {
      await pumpApp(tester, await _seeded(), size: const Size(700, 900));
      expect(find.byType(NavigationBar), findsNothing);
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.extended, isFalse);
      expect(rail.labelType, NavigationRailLabelType.all);
      expect(find.byTooltip('Quick log food, barcode, or photo'), findsOneWidget);
      await openTab(tester, 'Profile');
      expect(find.text('Profile & Goals'), findsOneWidget);
      // The rail's add button stays on every tab.
      expect(find.byTooltip('Quick log food, barcode, or photo'), findsOneWidget);
    });

    testWidgets('wide window: an extended rail with a Quick Log button', (tester) async {
      await pumpApp(tester, await _seeded(), size: const Size(1280, 800));
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.extended, isTrue);
      expect(find.widgetWithText(FilledButton, 'Quick Log'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Quick Log'));
      await tester.pumpAndSettle();
      expect(find.text('Add 250 ml Water'), findsOneWidget);
    });

    testWidgets('content never grows wider than 1120 dp', (tester) async {
      await pumpApp(tester, await _seeded(), size: const Size(1920, 1080));
      final list = tester.getRect(find.byType(ListView).first);
      expect(list.width, lessThanOrEqualTo(1120));
      // Centred in the space beside the 256 dp rail.
      expect(list.center.dx, closeTo(256 + (1920 - 256) / 2, 1));
    });

    testWidgets('the alert badge appears on the Today destination of the rail too', (
      tester,
    ) async {
      final store = await _seeded();
      await store.saveProfile(store.profile.copyWith(dailyCalorieGoal: 800));
      await store.logFood(food: sampleFood(calories: 900), mealType: MealType.dinner);
      await pumpApp(tester, store, size: const Size(900, 900));
      final badges = tester.widgetList<Badge>(find.byType(Badge));
      expect(badges.any((b) => b.isLabelVisible), isTrue);
    });
  });

  group('every tab at the extremes', () {
    const sizes = <String, Size>{
      'smallest phone 320x480': Size(320, 480),
      'narrow and tall 320x900': Size(320, 900),
      'short landscape 640x320': Size(640, 320),
      'largest 1920x1200': Size(1920, 1200),
      'ultra-wide 2560x600': Size(2560, 600),
    };

    for (final entry in sizes.entries) {
      for (final brightness in Brightness.values) {
        testWidgets('${entry.key}, ${brightness.name}: all four tabs lay out', (tester) async {
          final store = await _seeded();
          await store.saveBodyMetric(
            BodyMetric(
              id: '',
              ownerId: '',
              dateKey: store.selectedDateKey,
              weightKg: 70,
              bodyFatPct: 18,
              source: 'manual',
              recordedAt: DateTime.now().toUtc().toIso8601String(),
            ),
            adaptGoalsIfEnabled: false,
          );
          await pumpApp(tester, store, size: entry.value, brightness: brightness);
          for (final tab in ['Log', 'Insights', 'Profile', 'Today']) {
            await openTab(tester, tab);
            expect(tester.takeException(), isNull, reason: tab);
          }
        });
      }
    }

    testWidgets('resizing from the largest to the smallest window keeps the open tab', (
      tester,
    ) async {
      final store = await _seeded();
      await pumpApp(tester, store, size: const Size(1920, 1200));
      await openTab(tester, 'Insights');
      tester.view.physicalSize = const Size(320, 480);
      await tester.pumpAndSettle();
      expect(find.text('Daily Calories'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      tester.view.physicalSize = const Size(1920, 1200);
      await tester.pumpAndSettle();
      expect(find.text('Daily Calories'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
