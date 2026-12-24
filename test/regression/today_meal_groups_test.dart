// Today screen: the four meal groups open and close from their header.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_motion.dart';
import 'package:the_wong_nutrition/widgets/meal_entry_card.dart';

import 'support.dart';

/// A window tall enough to show the whole Today screen without scrolling.
const _tall = Size(412, 2400);

NutritionStore _store() {
  final store = localStore();
  addTearDown(store.dispose);
  return store;
}

Future<void> _log(NutritionStore store, String name, MealType meal, {double calories = 400}) =>
    store.logFood(food: sampleFood(name: name, calories: calories), mealType: meal);

/// The header of a meal group, found by what a screen reader says for it.
Finder _header(String startsWith) => find.bySemanticsLabel(RegExp('^${RegExp.escape(startsWith)}'));

void main() {
  group('closed by default', () {
    testWidgets('a meal with food starts closed and shows no cards', (tester) async {
      final store = _store();
      await _log(store, 'Toast', MealType.breakfast);
      await pumpApp(tester, store, size: _tall);
      expect(find.byType(MealEntryCard), findsNothing);
      expect(find.byTooltip('Remove meal'), findsNothing);
    });

    testWidgets('a closed meal previews its first two foods on one line', (tester) async {
      final store = _store();
      // The store lists the newest entry first.
      await _log(store, 'Third', MealType.lunch);
      await _log(store, 'Second', MealType.lunch);
      await _log(store, 'First', MealType.lunch);
      await pumpApp(tester, store, size: _tall);

      final preview = find.text('First, Second');
      expect(preview, findsOneWidget);
      expect(tester.widget<Text>(preview).maxLines, 1);
      expect(find.textContaining('Third'), findsNothing);
    });

    testWidgets('a closed meal with one food previews just that food', (tester) async {
      final store = _store();
      await _log(store, 'Only Dish', MealType.dinner);
      await pumpApp(tester, store, size: _tall);
      expect(find.text('Only Dish'), findsOneWidget);
      expect(find.byType(MealEntryCard), findsNothing);
    });

    testWidgets('a closed meal still shows its total', (tester) async {
      final store = _store();
      await _log(store, 'Toast', MealType.breakfast, calories: 150);
      await _log(store, 'Egg', MealType.breakfast, calories: 70);
      await _log(store, 'Rice', MealType.lunch, calories: 500);
      await pumpApp(tester, store, size: _tall);
      expect(find.text('220 kcal'), findsOneWidget);
      expect(find.text('500 kcal'), findsOneWidget);
    });
  });

  group('opening and closing', () {
    testWidgets('a header tap shows the cards and hides the preview; another hides them', (
      tester,
    ) async {
      final store = _store();
      await _log(store, 'Second', MealType.lunch);
      await _log(store, 'First', MealType.lunch);
      await pumpApp(tester, store, size: _tall);

      await toggleMealGroup(tester, 'Lunch');
      expect(find.byType(MealEntryCard), findsNWidgets(2));
      expect(find.text('First, Second'), findsNothing);
      expect(find.widgetWithText(MealEntryCard, 'First'), findsOneWidget);

      await toggleMealGroup(tester, 'Lunch');
      expect(find.byType(MealEntryCard), findsNothing);
      expect(find.text('First, Second'), findsOneWidget);
    });

    testWidgets('opening one meal leaves the others closed', (tester) async {
      final store = _store();
      await _log(store, 'Toast', MealType.breakfast);
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);

      await toggleMealGroup(tester, 'Lunch');
      expect(find.widgetWithText(MealEntryCard, 'Rice'), findsOneWidget);
      expect(find.widgetWithText(MealEntryCard, 'Toast'), findsNothing);
      expect(find.text('Toast'), findsOneWidget, reason: 'Breakfast still shows its preview');
    });

    testWidgets('the chevron points down when closed and turns half way round when open', (
      tester,
    ) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);

      AnimatedRotation chevron() => tester.widget<AnimatedRotation>(
        find.ancestor(
          of: find.byIcon(Icons.expand_more_rounded),
          matching: find.byType(AnimatedRotation),
        ),
      );
      expect(chevron().turns, 0);
      await toggleMealGroup(tester, 'Lunch');
      expect(chevron().turns, 0.5);
      await toggleMealGroup(tester, 'Lunch');
      expect(chevron().turns, 0);
    });

    testWidgets('an open meal stays open when a food is added to it or to another meal', (
      tester,
    ) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      await toggleMealGroup(tester, 'Lunch');

      await _log(store, 'Soup', MealType.lunch);
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsNWidgets(2));

      await _log(store, 'Toast', MealType.breakfast);
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsNWidgets(2), reason: 'Breakfast opens closed');
      expect(find.widgetWithText(MealEntryCard, 'Soup'), findsOneWidget);
      expect(find.text('Toast'), findsOneWidget);
    });

    testWidgets('a closed meal stays closed when a food is added to it', (tester) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      await _log(store, 'Soup', MealType.lunch);
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsNothing);
      expect(find.text('Soup, Rice'), findsOneWidget);
    });

    testWidgets('an open meal stays open across a visit to another tab', (tester) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      await toggleMealGroup(tester, 'Lunch');
      await openTab(tester, 'Insights');
      expect(find.byType(MealEntryCard), findsNothing);
      await openTab(tester, 'Today');
      expect(find.byType(MealEntryCard), findsOneWidget);
    });

    testWidgets('an open meal stays open when the window grows into the two-column layout', (
      tester,
    ) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      await toggleMealGroup(tester, 'Lunch');
      setWindow(tester, const Size(1024, 2400));
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsOneWidget);
    });

    testWidgets('removing the last food of an open meal brings back the empty row', (
      tester,
    ) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      await toggleMealGroup(tester, 'Lunch');
      await tester.tap(find.byTooltip('Remove meal'));
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsNothing);
      expect(find.text('Nothing logged yet. Tap to add.'), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('twenty quick taps on a header end where they began', (tester) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      for (var i = 0; i < 20; i++) {
        await tester.tap(find.text('Lunch'));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('empty meals', () {
    testWidgets('every empty meal shows 0 kcal and has no chevron', (tester) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      // Breakfast, Dinner and Snacks.
      expect(find.text('0 kcal'), findsNWidgets(3));
      expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);
    });

    testWidgets('tapping the header of an empty meal opens Log for that meal', (tester) async {
      final store = _store();
      await pumpApp(tester, store, size: _tall);
      await tester.tap(find.text('Dinner'));
      await tester.pumpAndSettle();
      expect(find.text('Log Meal'), findsOneWidget);
      expect(
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Dinner')).selected,
        isTrue,
      );
    });
  });

  group('motion', () {
    testWidgets('the group changes size over the medium duration', (tester) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      final sizes = tester.widgetList<AnimatedSize>(
        find.descendant(of: find.byType(ListView), matching: find.byType(AnimatedSize)),
      );
      expect(sizes.map((s) => s.duration), everyElement(AppMotion.medium));

      // Half way through, the group is taller than closed but not yet full.
      final lunch = find.ancestor(of: find.text('Rice'), matching: find.byType(AnimatedSize));
      final closed = tester.getSize(lunch).height;
      await tester.tap(find.text('Lunch'));
      await tester.pump();
      await tester.pump(AppMotion.medium ~/ 2);
      final midway = tester.getSize(lunch.first).height;
      await tester.pumpAndSettle();
      final open = tester.getSize(lunch.first).height;
      expect(midway, greaterThan(closed));
      expect(midway, lessThan(open));
    });

    testWidgets('with reduce motion on, the group opens at once', (tester) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: _tall, reduceMotion: true);
      final snacksTop = tester.getTopLeft(find.text('Snacks')).dy;

      await tester.tap(find.text('Lunch'));
      await tester.pump();
      expect(find.byType(MealEntryCard), findsOneWidget);
      // Everything below has already moved to its final place.
      final afterOneFrame = tester.getTopLeft(find.text('Snacks')).dy;
      expect(afterOneFrame, greaterThan(snacksTop));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Snacks')).dy, afterOneFrame);
      expect(takeAllExceptions(tester), isEmpty);

      final chevron = tester.widget<AnimatedRotation>(
        find.ancestor(
          of: find.byIcon(Icons.expand_more_rounded),
          matching: find.byType(AnimatedRotation),
        ),
      );
      expect(chevron.duration, Duration.zero);
    });
  });

  group('accessibility', () {
    testWidgets('the header says whether the group is expanded or collapsed', (tester) async {
      final handle = tester.ensureSemantics();
      final store = _store();
      await _log(store, 'Rice', MealType.lunch, calories: 500);
      await pumpApp(tester, store, size: _tall);

      expect(_header('Lunch, 500 kcal, collapsed'), findsOneWidget);
      await toggleMealGroup(tester, 'Lunch');
      expect(_header('Lunch, 500 kcal, expanded'), findsOneWidget);
      expect(_header('Lunch, 500 kcal, collapsed'), findsNothing);
      handle.dispose();
    });

    testWidgets('the header of an empty meal says there is nothing logged', (tester) async {
      final handle = tester.ensureSemantics();
      final store = _store();
      await pumpApp(tester, store, size: _tall);
      expect(_header('Breakfast, 0 kcal, nothing logged'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the header is a button a screen reader can activate', (tester) async {
      final handle = tester.ensureSemantics();
      final store = _store();
      await _log(store, 'Rice', MealType.lunch, calories: 500);
      await pumpApp(tester, store, size: _tall);

      expect(
        tester.getSemantics(_header('Lunch, 500 kcal, collapsed')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      tester.semantics.tap(find.semantics.byLabel(RegExp('^Lunch, 500 kcal, collapsed')));
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsOneWidget);
      handle.dispose();
    });

    testWidgets('every header is at least 48 dp tall, open, closed and empty', (tester) async {
      final handle = tester.ensureSemantics();
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await _log(store, 'Toast', MealType.breakfast);
      await pumpApp(tester, store, size: _tall);
      await toggleMealGroup(tester, 'Lunch');

      for (final label in ['Breakfast, ', 'Lunch, ', 'Dinner, ', 'Snacks, ']) {
        final size = tester.getSemantics(_header(label)).rect.size;
        expect(size.height, greaterThanOrEqualTo(48), reason: label);
        expect(size.width, greaterThanOrEqualTo(48), reason: label);
      }
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  group('small screens and large text', () {
    const longName = 'Extraordinarily long dish name that goes on and on and on and on';

    for (final brightness in Brightness.values) {
      testWidgets('320 dp wide at text scale 2.0, ${brightness.name}: closed and open lay out', (
        tester,
      ) async {
        final store = _store();
        await _log(store, longName, MealType.lunch, calories: 9999);
        await _log(store, '🍜🍣🍛🍲🥗🍱🍙🍚🍘🍥', MealType.lunch, calories: 9999);
        await _log(store, 'Toast', MealType.breakfast);
        await pumpApp(
          tester,
          store,
          size: const Size(320, 4000),
          textScale: 2.0,
          brightness: brightness,
        );
        expect(takeAllExceptions(tester), isEmpty, reason: 'closed');

        await toggleMealGroup(tester, 'Lunch');
        expect(find.byType(MealEntryCard), findsNWidgets(2));
        await toggleMealGroup(tester, 'Breakfast');
        expect(find.byType(MealEntryCard), findsNWidgets(3));
        expect(takeAllExceptions(tester), isEmpty, reason: 'open');

        await toggleMealGroup(tester, 'Lunch');
        expect(find.byType(MealEntryCard), findsOneWidget);
        expect(takeAllExceptions(tester), isEmpty, reason: 'closed again');
      });
    }

    testWidgets('the preview and the header stay inside a 320 dp screen', (tester) async {
      final store = _store();
      await _log(store, longName, MealType.lunch);
      await _log(store, longName, MealType.lunch);
      await pumpApp(tester, store, size: const Size(320, 4000), textScale: 2.0);
      final preview = tester.getRect(find.textContaining(longName));
      expect(preview.left, greaterThanOrEqualTo(0));
      expect(preview.right, lessThanOrEqualTo(320));
      expect(tester.getRect(find.byTooltip('Add to Lunch')).right, lessThanOrEqualTo(320));
    });

    testWidgets('a foldable cover screen in the two-column layout opens and closes', (
      tester,
    ) async {
      final store = _store();
      await _log(store, 'Rice', MealType.lunch);
      await pumpApp(tester, store, size: const Size(720, 2400));
      await toggleMealGroup(tester, 'Lunch');
      expect(find.byType(MealEntryCard), findsOneWidget);
      await toggleMealGroup(tester, 'Lunch');
      expect(find.byType(MealEntryCard), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
