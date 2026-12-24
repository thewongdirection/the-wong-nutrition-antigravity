// Accessibility: screen-reader labels, touch target size, labelled controls
// and large text. (Text contrast is checked from the palette itself in
// test/app_theme_test.dart; Flutter's screenshot-based contrast guideline
// misreads small anti-aliased text here, so it is not used.)
//
// The default test font draws every character as a full square, about twice
// as wide as real text, which would make large-text checks fail for no real
// reason. This file loads the app's own font (shipped in tool/mockups/fonts)
// so text takes the room it takes on a phone.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/macro_ring.dart';
import 'package:the_wong_nutrition/widgets/macro_split_bar.dart';
import 'package:the_wong_nutrition/widgets/meal_entry_card.dart';

import 'support.dart';

const _tabs = ['Today', 'Log', 'Insights', 'Profile'];

Future<NutritionStore> _seeded() async {
  final store = localStore();
  addTearDown(store.dispose);
  await store.logFood(food: sampleFood(name: 'Seed Dish'), mealType: MealType.lunch);
  await store.addWater(500);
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
  return store;
}

Future<void> _loadAppFont() async {
  final loader = FontLoader('Roboto');
  for (final weight in [400, 500, 600, 700, 800]) {
    final bytes = File('tool/mockups/fonts/PlusJakartaSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  setUpAll(_loadAppFont);

  group('screen-reader labels', () {
    testWidgets('each macro ring is announced as one sentence', (tester) async {
      final handle = tester.ensureSemantics();
      final store = await _seeded();
      await pumpApp(tester, store, size: const Size(412, 2400));
      expect(find.bySemanticsLabel('Protein 20 of 165g'), findsOneWidget);
      expect(find.bySemanticsLabel('Carbs 50 of 220g'), findsOneWidget);
      expect(find.bySemanticsLabel('Fat 10 of 70g'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a macro over its goal says so', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(useGoogleFonts: false),
          home: const Scaffold(
            body: MacroRing(label: 'Fat', consumed: 90, goal: 70, color: Colors.orange),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Fat 90 of 70g, over goal'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('every icon-only button on Today has a spoken name', (tester) async {
      final store = await _seeded();
      await pumpApp(tester, store, size: const Size(412, 2400));
      await toggleMealGroup(tester, 'Lunch');
      for (final tip in [
        'Previous day',
        'Next day',
        'Add 250 ml water',
        'Remove 250 ml',
        'Remove meal',
        'Add to Breakfast',
        'Add to Lunch',
        'Add to Dinner',
        'Add to Snacks',
        'Quick log food, barcode, or photo',
      ]) {
        expect(find.byTooltip(tip), findsOneWidget, reason: tip);
      }
    });

    testWidgets('a meal photo is described by the dish name', (tester) async {
      final handle = tester.ensureSemantics();
      final png = tinyPng();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(useGoogleFonts: false),
          home: Scaffold(
            body: MealEntryCard(
              entry: sampleEntry(
                foodName: 'Sample Curry',
                photoDataUrl: Uri.dataFromBytes(png, mimeType: 'image/png').toString(),
              ),
              tint: Colors.orange,
              onDelete: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.bySemanticsLabel('Photo of Sample Curry'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the energy split bar is described in percentages that add up', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(useGoogleFonts: false),
          home: const Scaffold(body: MacroSplitBar(proteinG: 25, carbsG: 50, fatG: 100 / 9)),
        ),
      );
      await tester.pumpAndSettle();
      // 100 + 200 + 100 kcal: 25%, 50%, 25%.
      expect(
        find.bySemanticsLabel('Energy from protein 25%, carbs 50%, fat 25%'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('guidelines', () {
    for (final brightness in Brightness.values) {
      for (final tab in _tabs) {
        // BUG (on Today and Insights): the Daily/Weekly and 7D/30D switches
        // use a compact density and are 40 dp tall, under the 48 dp minimum
        // the storyboard promises for touch targets.
        testWidgets('$tab, ${brightness.name}: touch targets are at least 48 dp', (tester) async {
          final handle = tester.ensureSemantics();
          final store = await _seeded();
          await pumpApp(tester, store, brightness: brightness);
          await openTab(tester, tab);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          handle.dispose();
        });

        testWidgets('$tab, ${brightness.name}: every control that can be tapped has a name', (
          tester,
        ) async {
          final handle = tester.ensureSemantics();
          final store = await _seeded();
          await pumpApp(tester, store, brightness: brightness);
          await openTab(tester, tab);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          handle.dispose();
        });
      }
    }
  });

  group('large text', () {
    /// Opens [tab] at [scale] and returns what broke on that tab alone.
    Future<List<Object>> openAt(WidgetTester tester, String tab, double scale, Size size) async {
      final store = await _seeded();
      await pumpApp(tester, store, textScale: scale, size: size);
      if (tab != 'Today') {
        // Today is always built first; its own problems are checked in the
        // Today test, so set them aside here.
        takeAllExceptions(tester);
        await openTab(tester, tab);
      }
      return takeAllExceptions(tester);
    }

    for (final tab in _tabs) {
      testWidgets('$tab at text scale 1.3 on a 360 dp phone lays out', (tester) async {
        expect(await openAt(tester, tab, 1.3, const Size(360, 800)), isEmpty);
      });
    }

    // BUG (on Today): the calorie ring is a fixed 186 dp while the three
    // lines of text inside it grow with the text size. At double-size text
    // they no longer fit and overflow the ring by about 26 dp.
    for (final tab in _tabs) {
      testWidgets('$tab at text scale 2.0 on a 412 dp phone lays out', (tester) async {
        expect(await openAt(tester, tab, 2.0, const Size(412, 915)), isEmpty);
      });
    }

    testWidgets('large text and reduce motion together: every tab opens', (tester) async {
      final store = await _seeded();
      await pumpApp(tester, store, textScale: 2.0, reduceMotion: true, size: const Size(600, 1000));
      for (final tab in _tabs) {
        await openTab(tester, tab);
      }
      takeAllExceptions(tester);
      await openTab(tester, 'Today');
      expect(find.text("Today's Meals"), findsOneWidget);
      takeAllExceptions(tester);
    });

    testWidgets('text really is drawn larger when the phone asks for it', (tester) async {
      final store = await _seeded();
      await pumpApp(tester, store, size: const Size(800, 2400));
      final normal = tester.getSize(find.text("Today's Meals")).height;
      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester, store, size: const Size(800, 2400), textScale: 2.0);
      final large = tester.getSize(find.text("Today's Meals")).height;
      expect(large, closeTo(normal * 2, normal * 0.2));
      takeAllExceptions(tester);
    });
  });
}
