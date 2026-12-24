// Navigation, kept in a file of its own: going to another tab and straight
// back before the tab transition has finished.
// A failure here can leave the widget tree in a broken state, which would
// make every later test in the same file fail for no reason of its own.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';

import 'support.dart';

void main() {
  // BUG: each tab's screen carries a GlobalKey, and the tab transition keeps
  // the outgoing screen in the tree for 280 ms while it fades out. Returning
  // to a tab inside that time puts the same GlobalKey in the tree twice:
  // Flutter reports "Duplicate GlobalKey detected in widget tree" and may
  // cut part of the screen out.
  testWidgets('going to Log and straight back to Today within the transition is safe', (
    tester,
  ) async {
    final store = localStore();
    addTearDown(store.dispose);
    await store.logFood(food: sampleFood(name: 'Seed Dish'), mealType: MealType.lunch);
    await pumpApp(tester, store);

    Finder tab(String label) =>
        find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

    await tester.tap(tab('Log'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(tab('Today'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    final errors = takeAllExceptions(tester);
    expect(errors, isEmpty);
    expect(find.text("Today's Meals"), findsOneWidget);
    expect(find.text('Seed Dish'), findsOneWidget);
  });
}
