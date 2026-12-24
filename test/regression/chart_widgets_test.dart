// The chart and card widgets on their own, at the edges of their inputs.
import 'dart:ui' show PictureRecorder;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/food_result_card.dart';
import 'package:the_wong_nutrition/widgets/macro_charts.dart';
import 'package:the_wong_nutrition/widgets/macro_ring.dart';
import 'package:the_wong_nutrition/widgets/macro_split_bar.dart';
import 'package:the_wong_nutrition/widgets/meal_entry_card.dart';
import 'package:the_wong_nutrition/widgets/ring_painter.dart';

import 'support.dart';

Future<void> _pump(WidgetTester tester, Widget child, {double width = 360, bool light = false}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: light ? AppTheme.light(useGoogleFonts: false) : AppTheme.dark(useGoogleFonts: false),
      home: Scaffold(
        body: Center(child: SizedBox(width: width, child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

typedef _Point = ({String dateKey, String label, double calories, double proteinG});

List<_Point> _points(List<double> calories) => [
  for (var i = 0; i < calories.length; i++)
    (
      dateKey: '2026-03-${(i + 1).toString().padLeft(2, '0')}',
      label: '${i + 1}',
      calories: calories[i],
      proteinG: 0,
    ),
];

RingPainter _ring(WidgetTester tester, Type owner) =>
    tester
            .widget<CustomPaint>(
              find.descendant(of: find.byType(owner), matching: find.byType(CustomPaint)).first,
            )
            .painter!
        as RingPainter;

void main() {
  group('CalorieRing', () {
    testWidgets('nothing eaten: all of the goal is left and the ring is empty', (tester) async {
      await _pump(tester, const CalorieRing(consumed: 0, goal: 2000, periodLabel: 'today'));
      expect(find.text('0'), findsOneWidget);
      expect(find.text('2,000 left · today'), findsOneWidget);
      expect(_ring(tester, CalorieRing).progress, 0);
    });

    testWidgets('half way: the ring is half full', (tester) async {
      await _pump(tester, const CalorieRing(consumed: 1000, goal: 2000, periodLabel: 'today'));
      expect(_ring(tester, CalorieRing).progress, closeTo(0.5, 1e-6));
      expect(find.text('1,000 left · today'), findsOneWidget);
    });

    testWidgets('over the goal: full ring, danger colour and the overshoot', (tester) async {
      await _pump(tester, const CalorieRing(consumed: 2600, goal: 2000, periodLabel: 'week'));
      final ring = _ring(tester, CalorieRing);
      expect(ring.progress, 1);
      expect(ring.color, AppColors.dark.danger);
      expect(find.text('+600 over · week'), findsOneWidget);
    });

    testWidgets('a zero or negative goal falls back to 2,000', (tester) async {
      for (final goal in [0, -500]) {
        await _pump(tester, CalorieRing(consumed: 500, goal: goal, periodLabel: 'today'));
        expect(find.text('of 2,000 kcal'), findsOneWidget);
        expect(find.text('1,500 left · today'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('a negative amount eaten shows an empty ring, not a broken one', (tester) async {
      await _pump(tester, const CalorieRing(consumed: -300, goal: 2000, periodLabel: 'today'));
      expect(_ring(tester, CalorieRing).progress, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a billion calories still fits inside the ring', (tester) async {
      await _pump(tester, const CalorieRing(consumed: 1e9, goal: 2000, periodLabel: 'today'));
      expect(find.text('1,000,000,000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('MacroRing', () {
    testWidgets('exactly at the goal is full but not over', (tester) async {
      await _pump(
        tester,
        const MacroRing(label: 'Protein', consumed: 165, goal: 165, color: Colors.blue),
      );
      expect(_ring(tester, MacroRing).progress, 1);
      expect(find.text('of 165g'), findsOneWidget);
      expect(find.text('over 165g'), findsNothing);
    });

    testWidgets('fits a very narrow slot without overflowing', (tester) async {
      await _pump(
        tester,
        const MacroRing(label: 'Carbohydrates', consumed: 12345, goal: 220, color: Colors.blue),
        width: 48,
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(MacroRing)).width, lessThanOrEqualTo(48));
    });

    testWidgets('a negative amount shows an empty ring', (tester) async {
      await _pump(
        tester,
        const MacroRing(label: 'Fat', consumed: -20, goal: 70, color: Colors.blue),
      );
      expect(_ring(tester, MacroRing).progress, 0);
      expect(tester.takeException(), isNull);
    });
  });

  group('MacroProgressRow', () {
    FractionallySizedBox bar(WidgetTester tester) =>
        tester.widget<FractionallySizedBox>(find.byType(FractionallySizedBox));

    testWidgets('shows amount over goal with its unit and a proportional bar', (tester) async {
      await _pump(
        tester,
        const MacroProgressRow(label: 'Weekly Protein', consumed: 300, goal: 1200, color: Colors.blue),
      );
      expect(find.text('300 / 1200g'), findsOneWidget);
      expect(bar(tester).widthFactor, closeTo(0.25, 1e-6));
      expect(find.text('OVER'), findsNothing);
    });

    testWidgets('over the goal: a full bar and an OVER tag', (tester) async {
      await _pump(
        tester,
        const MacroProgressRow(
          label: 'Weekly Calories',
          consumed: 20000,
          goal: 15400,
          color: Colors.blue,
          unit: ' kcal',
        ),
      );
      expect(find.text('20000 / 15400 kcal'), findsOneWidget);
      expect(bar(tester).widthFactor, 1);
      expect(find.text('OVER'), findsOneWidget);
    });

    testWidgets('a zero goal and a negative amount do not break the bar', (tester) async {
      await _pump(
        tester,
        const MacroProgressRow(label: 'Weekly Carbs', consumed: 0, goal: 0, color: Colors.blue),
      );
      expect(bar(tester).widthFactor, 0);
      await _pump(
        tester,
        const MacroProgressRow(label: 'Weekly Carbs', consumed: -50, goal: 100, color: Colors.blue),
      );
      expect(bar(tester).widthFactor, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long label and huge numbers fit a narrow pane', (tester) async {
      await _pump(
        tester,
        const MacroProgressRow(
          label: 'Weekly Carbohydrates Including Fibre',
          consumed: 123456789,
          goal: 987654321,
          color: Colors.blue,
        ),
        width: 200,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('CalorieBarChart', () {
    testWidgets('no days at all draws an empty chart', (tester) async {
      await _pump(tester, const CalorieBarChart(points: [], goalCalories: 2000));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(CalorieBarChart)).height, 150);
    });

    testWidgets('all-zero days draw the smallest bars', (tester) async {
      await _pump(tester, CalorieBarChart(points: _points(List.filled(7, 0)), goalCalories: 2000));
      final bars = tester.widgetList<AnimatedContainer>(find.byType(AnimatedContainer));
      expect(bars, hasLength(7));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a zero goal with zero days does not divide by zero', (tester) async {
      await _pump(tester, CalorieBarChart(points: _points([0, 0, 0]), goalCalories: 0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('bars over the goal use the danger colour, others the accent', (tester) async {
      await _pump(
        tester,
        CalorieBarChart(points: _points([1000, 2000, 2001]), goalCalories: 2000),
      );
      final colours = tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .map((c) => (c.decoration! as BoxDecoration).color)
          .toList();
      expect(colours, [AppColors.dark.accent, AppColors.dark.accent, AppColors.dark.danger]);
    });

    testWidgets('thirty days thin their labels to every fifth day and the last', (tester) async {
      await _pump(
        tester,
        CalorieBarChart(
          points: _points([for (var i = 0; i < 30; i++) 500.0 + i]),
          goalCalories: 2000,
        ),
        width: 600,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
      expect(find.text('30'), findsOneWidget);
      expect(find.text('2'), findsNothing);
    });

    // BUG: in the 30-day view each day gets under 12 dp on a phone, so a
    // two-digit day label wraps onto two lines. The chart reserves room for
    // one line only; on a day that is over the goal (a bar near full height)
    // the column no longer fits and overflows at the bottom.
    testWidgets('thirty days with days just over the goal fit a phone-width card', (
      tester,
    ) async {
      await _pump(
        tester,
        CalorieBarChart(
          points: _points([for (var i = 0; i < 30; i++) 2100.0]),
          goalCalories: 2000,
        ),
        // A 360 dp phone: 360 - 32 page padding - 36 card padding.
        width: 292,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('one enormous day does not push other bars out of the chart', (tester) async {
      await _pump(tester, CalorieBarChart(points: _points([1e7, 1800, 0]), goalCalories: 2000));
      expect(tester.takeException(), isNull);
    });
  });

  group('WeightSparklineChart', () {
    List<({String label, double value})> weights(List<double> values) => [
      for (var i = 0; i < values.length; i++) (label: 'd$i', value: values[i]),
    ];

    testWidgets('no readings shows a prompt', (tester) async {
      await _pump(tester, const WeightSparklineChart(weights: []));
      expect(find.textContaining('log weight to see trend'), findsOneWidget);
    });

    testWidgets('one reading shows one date label', (tester) async {
      await _pump(tester, WeightSparklineChart(weights: weights([70])));
      expect(find.text('d0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('many readings show the first and last date only', (tester) async {
      await _pump(
        tester,
        WeightSparklineChart(weights: weights([for (var i = 0; i < 90; i++) 70 + i * 0.1])),
      );
      expect(find.text('d0'), findsOneWidget);
      expect(find.text('d89'), findsOneWidget);
      expect(find.text('d45'), findsNothing);
    });

    testWidgets('identical, extreme and wildly different readings all draw', (tester) async {
      for (final values in [
        [70.0, 70.0, 70.0],
        [25.0, 300.0],
        [0.0, 0.0],
        [-5.0, 1e6],
      ]) {
        await _pump(tester, WeightSparklineChart(weights: weights(values)));
        expect(tester.takeException(), isNull, reason: '$values');
      }
    });
  });

  group('RingPainter', () {
    test('progress outside 0..1 paints without error', () {
      for (final p in [-1.0, 0.0, 0.5, 1.0, 7.0]) {
        final recorder = PictureRecorder();
        RingPainter(progress: p, color: Colors.red, trackColor: Colors.grey).paint(
          Canvas(recorder),
          const Size(100, 100),
        );
        recorder.endRecording().dispose();
      }
    });

    test('a zero-size or tiny box paints without error', () {
      for (final size in [Size.zero, const Size(4, 4), const Size(200, 1)]) {
        final recorder = PictureRecorder();
        const RingPainter(progress: 0.5, color: Colors.red, trackColor: Colors.grey).paint(
          Canvas(recorder),
          size,
        );
        recorder.endRecording().dispose();
      }
    });
  });

  group('FoodResultCard', () {
    testWidgets('a food with all zeros shows zeros and an empty split bar', (tester) async {
      await _pump(
        tester,
        FoodResultCard(
          item: sampleFood(name: 'Water', calories: 0, proteinG: 0, carbsG: 0, fatG: 0),
          onOpen: () {},
          onQuickAdd: () {},
        ),
      );
      expect(find.text('0 kcal'), findsOneWidget);
      expect(find.text('0g P'), findsOneWidget);
      expect(MacroSplitBar.shares(proteinG: 0, carbsG: 0, fatG: 0), [0, 0, 0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a very long unicode name wraps inside a 320 dp phone', (tester) async {
      await _pump(
        tester,
        FoodResultCard(
          item: sampleFood(
            name: 'Nasi lemak ayam goreng berempah dengan sambal 🌶️ 椰浆饭 ' * 4,
            servingLabel: '1 very large family-sized sharing plate (approximately 1200g)',
          ),
          onOpen: () {},
          onQuickAdd: () {},
        ),
        width: 288,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping the row and tapping quick add are separate actions', (tester) async {
      var opened = 0;
      var added = 0;
      await _pump(
        tester,
        FoodResultCard(
          item: sampleFood(name: 'Sample Bowl'),
          onOpen: () => opened++,
          onQuickAdd: () => added++,
        ),
      );
      await tester.tap(find.text('Sample Bowl'));
      await tester.pumpAndSettle();
      expect((opened, added), (1, 0));
      await tester.tap(find.byTooltip('Quick add Sample Bowl'));
      await tester.pumpAndSettle();
      expect((opened, added), (1, 1));
    });

    testWidgets('a Nutri-Grade shows only when the food has one', (tester) async {
      await _pump(
        tester,
        FoodResultCard(item: sampleFood(), onOpen: () {}, onQuickAdd: () {}),
      );
      expect(find.text('B'), findsNothing);
      await _pump(
        tester,
        FoodResultCard(
          item: const FoodItem(
            id: 'g',
            name: 'Graded Drink',
            source: FoodSource.openFoodFacts,
            servingLabel: '100g',
            calories: 40,
            proteinG: 0,
            carbsG: 10,
            fatG: 0,
            nutriGrade: 'B',
          ),
          onOpen: () {},
          onQuickAdd: () {},
        ),
      );
      expect(find.text('B'), findsOneWidget);
    });
  });

  group('MealEntryCard', () {
    testWidgets('each source has its own icon', (tester) async {
      const icons = {
        FoodSource.photo: Icons.camera_alt_outlined,
        FoodSource.barcode: Icons.qr_code_2_rounded,
        FoodSource.openFoodFacts: Icons.qr_code_2_rounded,
        FoodSource.custom: Icons.bookmark_outline_rounded,
        FoodSource.sgFoodId: Icons.restaurant_rounded,
      };
      for (final entry in icons.entries) {
        await _pump(
          tester,
          MealEntryCard(
            entry: sampleEntry(source: entry.key),
            tint: Colors.orange,
            onDelete: () {},
          ),
        );
        expect(find.byIcon(entry.value), findsOneWidget, reason: entry.key.id);
      }
    });

    testWidgets('decodePhoto copes with every kind of bad data URL', (tester) async {
      for (final bad in [
        '',
        'data:image/png;base64',
        'data:image/png;base64,',
        'data:image/png;base64,@@@@',
        'data:image/png;base64,abc',
        'no comma here',
        ',',
      ]) {
        expect(MealEntryCard.decodePhoto(bad), isNull, reason: bad);
      }
    });

    testWidgets('zero and huge numbers are shown rounded, in a 288 dp card', (tester) async {
      await _pump(
        tester,
        MealEntryCard(
          entry: sampleEntry(calories: 14999.6, proteinG: 999.5, carbsG: 0, fatG: 0.4),
          tint: Colors.orange,
          onDelete: () {},
        ),
        width: 288,
      );
      expect(find.text('15000 kcal'), findsOneWidget);
      expect(find.text('P 1000g'), findsOneWidget);
      expect(find.text('C 0g'), findsOneWidget);
      expect(find.text('F 0g'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the remove button reports once per tap', (tester) async {
      var deletes = 0;
      await _pump(
        tester,
        MealEntryCard(entry: sampleEntry(), tint: Colors.orange, onDelete: () => deletes++),
      );
      await tester.tap(find.byTooltip('Remove meal'));
      await tester.tap(find.byTooltip('Remove meal'));
      expect(deletes, 2);
    });
  });
}
