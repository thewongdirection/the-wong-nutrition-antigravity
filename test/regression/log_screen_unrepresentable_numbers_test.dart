// Kept in a file of its own: numbers typed into the custom food form and the
// meal photo form that cannot be represented (infinity, not-a-number).
// A failure here can leave the widget tree in a broken state, which would
// make every later test in the same file fail for no reason of its own.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

const _tall = Size(412, 2600);

Future<NutritionStore> _logCustomFood(
  WidgetTester tester, {
  required String name,
  required String calories,
}) async {
  final store = localStore();
  addTearDown(store.dispose);
  await pumpApp(tester, store, size: _tall);
  await openTab(tester, 'Log');
  await tester.tap(find.widgetWithText(ChoiceChip, 'Lunch'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Custom Food'));
  await tester.pumpAndSettle();
  await tester.enterText(find.widgetWithText(TextField, 'Food Name'), name);
  await tester.enterText(find.widgetWithText(TextField, 'Calories (kcal)'), calories);
  await tester.tap(find.text('Save & Log Food'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return store;
}

void main() {
  // BUG: the custom food form passes typed numbers through unchecked (the
  // meal photo form clamps the same fields to 0..10000). "1e400" parses to
  // infinity; logging it throws while rounding, the food is stored with
  // infinite calories and the day total becomes infinite.
  testWidgets('a number too large to represent does not break logging', (tester) async {
    final store = await _logCustomFood(tester, name: 'Huge Snack', calories: '1e400');
    final errors = takeAllExceptions(tester);
    expect(errors, isEmpty);
    expect(store.selectedDayTotals.calories.isFinite, isTrue);
  });

  // BUG: same form. "NaN" parses to not-a-number; the confirmation throws
  // while rounding and the day total becomes NaN, which the Today screen's
  // rings cannot round either.
  testWidgets('"NaN" typed as calories does not break logging', (tester) async {
    final store = await _logCustomFood(tester, name: 'Odd Snack', calories: 'NaN');
    final errors = takeAllExceptions(tester);
    expect(errors, isEmpty);
    expect(store.selectedDayTotals.calories.isNaN, isFalse);
  });

  // BUG: the meal photo form recomputes "Log N kcal" on every keystroke by
  // rounding the typed number. "NaN" (or a number too large to represent)
  // cannot be rounded, so the sheet's build throws and the form is replaced
  // by an error until the text is changed.
  testWidgets('"NaN" typed as calories in the meal photo form does not break the form', (
    tester,
  ) async {
    final store = localStore();
    addTearDown(store.dispose);
    await pumpApp(tester, store, size: _tall);
    await tester.tap(find.text('Meal Photo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Calories (kcal)'), 'NaN');
    await tester.pump();
    final errors = takeAllExceptions(tester);
    expect(errors, isEmpty);
    expect(find.textContaining('kcal to '), findsOneWidget);
  });
}
