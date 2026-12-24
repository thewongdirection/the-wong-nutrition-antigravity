import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/data/sg_food_id_catalog.dart';
import 'package:the_wong_nutrition/main.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

/// A window the app can find itself in while it is running.
class _Window {
  const _Window(this.name, this.size, {this.hinge});

  final String name;
  final Size size;
  final Rect? hinge;
}

/// Sizes a running app moves between: a foldable opening and closing, a
/// phone and a tablet rotating, and split-screen windows of several shapes.
const _windows = <_Window>[
  _Window('phone portrait', Size(412, 915)),
  _Window('phone landscape', Size(915, 412)),
  _Window('foldable folded', Size(340, 800)),
  _Window(
    'foldable unfolded',
    Size(720, 840),
    hinge: Rect.fromLTWH(346, 0, 28, 840),
  ),
  _Window('foldable folded again', Size(340, 800)),
  _Window('tablet portrait', Size(768, 1024)),
  _Window('tablet landscape', Size(1024, 768)),
  _Window('tablet split screen, half', Size(512, 768)),
  _Window('tablet split screen, third', Size(341, 768)),
  _Window('phone split screen, top half', Size(412, 450)),
  _Window('small square window', Size(320, 320)),
  _Window('desktop', Size(1280, 800)),
  _Window('phone portrait again', Size(412, 915)),
];

const _tabs = ['Today', 'Log', 'Insights', 'Profile'];

void _resize(WidgetTester tester, _Window window) {
  tester.view.physicalSize = window.size;
  tester.view.devicePixelRatio = 1.0;
  final hinge = window.hinge;
  tester.view.displayFeatures = [
    if (hinge != null)
      DisplayFeature(
        bounds: hinge,
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      ),
  ];
}

Future<NutritionStore> _seededStore() async {
  final store = NutritionStore(enableFirebase: false);
  await store.saveProfile(UserProfile.defaults());
  for (final query in ['Kaya Toast', 'Chicken Rice', 'Fish Soup']) {
    await store.logFood(
      food: SgFoodIdCatalog.search(query).first,
      mealType: MealType.lunch,
    );
  }
  await store.addWater(750);
  return store;
}

void main() {
  testWidgets('every tab lays out without overflow at every window size', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetDisplayFeatures);

    final store = await _seededStore();
    addTearDown(store.dispose);
    _resize(tester, _windows.first);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    for (final window in _windows) {
      _resize(tester, window);
      await tester.pumpAndSettle();
      for (final tab in _tabs) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '$tab tab in ${window.name} (${window.size})',
        );
      }
    }
  });

  testWidgets('resizing keeps the open tab and what was chosen on it', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetDisplayFeatures);

    final store = await _seededStore();
    addTearDown(store.dispose);
    _resize(tester, _windows.first);
    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    // Choose the weekly view on Today, then move through every size.
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    expect(find.text('Weekly Budget'), findsOneWidget);

    for (final window in _windows) {
      _resize(tester, window);
      await tester.pumpAndSettle();
      expect(
        find.text('Weekly Budget'),
        findsOneWidget,
        reason: 'weekly view kept in ${window.name}',
      );
    }

    // Open Insights and resize again: the same tab stays open.
    await tester.tap(find.text('Insights').last);
    await tester.pumpAndSettle();
    for (final window in _windows) {
      _resize(tester, window);
      await tester.pumpAndSettle();
      expect(
        find.text('Weekly Macro Targets'),
        findsOneWidget,
        reason: 'Insights stays open in ${window.name}',
      );
    }
    expect(store.selectedDayMeals, hasLength(3));
    expect(store.selectedDayWaterMl, 750);
  });
}
