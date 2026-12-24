import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/data/sg_food_id_catalog.dart';
import 'package:the_wong_nutrition/main.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/macro_ring.dart';
import 'package:the_wong_nutrition/widgets/meal_entry_card.dart';
import 'package:the_wong_nutrition/widgets/ring_painter.dart';

/// A valid 1x1 PNG, so photo cards can be built without the network.
const _pixelPng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.dark(useGoogleFonts: false),
  home: Scaffold(body: Center(child: child)),
);

MealEntry _entry({String photoDataUrl = ''}) => MealEntry(
  id: 'm1',
  ownerId: 'local',
  dateKey: '2026-12-24',
  mealType: MealType.lunch,
  foodName: 'Chicken Rice',
  source: photoDataUrl.isEmpty ? FoodSource.sgFoodId : FoodSource.photo,
  servingLabel: '1 plate',
  servings: 1,
  calories: 525,
  proteinG: 22,
  carbsG: 65,
  fatG: 20,
  photoDataUrl: photoDataUrl,
  loggedAt: '2026-12-24T12:00:00.000',
);

RingPainter _ringOf(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.descendant(
                of: find.byType(MacroRing),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter!
        as RingPainter;

void main() {
  group('RingPainter', () {
    RingPainter ring(
      double progress, {
      Color color = const Color(0xFF000000),
    }) => RingPainter(
      progress: progress,
      color: color,
      trackColor: const Color(0xFFFFFFFF),
    );

    test('repaints only when something visible changes', () {
      expect(ring(0.5).shouldRepaint(ring(0.5)), isFalse);
      expect(ring(0.5).shouldRepaint(ring(0.6)), isTrue);
      expect(
        ring(0.5).shouldRepaint(ring(0.5, color: const Color(0xFFFF0000))),
        isTrue,
      );
    });
  });

  group('MacroRing', () {
    testWidgets('springs to its share of the goal and announces it', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const MacroRing(
            label: 'Protein',
            consumed: 60,
            goal: 120,
            color: Color(0xFF3FDCC4),
          ),
        ),
      );
      expect(_ringOf(tester).progress, 0);
      await tester.pumpAndSettle();
      expect(_ringOf(tester).progress, closeTo(0.5, 1e-9));
      expect(find.text('60'), findsOneWidget);
      expect(find.text('of 120g'), findsOneWidget);
      expect(find.bySemanticsLabel('Protein 60 of 120g'), findsOneWidget);
    });

    testWidgets('turns to the danger colour when over the goal', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const MacroRing(
            label: 'Fat',
            consumed: 90,
            goal: 70,
            color: Color(0xFFE58BFF),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_ringOf(tester).color, AppColors.dark.danger);
      expect(_ringOf(tester).progress, 1);
      expect(find.text('over 70g'), findsOneWidget);
      expect(find.bySemanticsLabel('Fat 90 of 70g, over goal'), findsOneWidget);
    });

    testWidgets('a zero goal does not divide by zero', (tester) async {
      await tester.pumpWidget(
        _host(
          const MacroRing(
            label: 'Carbs',
            consumed: 0,
            goal: 0,
            color: Color(0xFFFFCB47),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_ringOf(tester).progress, 0);
      expect(tester.takeException(), isNull);
    });
  });

  group('MealEntryCard', () {
    test('decodePhoto accepts a data URL and rejects anything else', () {
      expect(MealEntryCard.decodePhoto(_pixelPng), isNotNull);
      expect(MealEntryCard.decodePhoto(''), isNull);
      expect(MealEntryCard.decodePhoto('not a data url'), isNull);
      expect(MealEntryCard.decodePhoto('data:image/png;base64,***'), isNull);
      expect(MealEntryCard.decodePhoto('data:image/png;base64,'), isNull);
    });

    testWidgets('leads with the photo when the food has one', (tester) async {
      await tester.pumpWidget(
        _host(
          MealEntryCard(
            entry: _entry(photoDataUrl: _pixelPng),
            tint: AppColors.dark.carbs,
            onDelete: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Chicken Rice'), findsOneWidget);
      expect(find.text('525 kcal'), findsOneWidget);
      expect(find.text('P 22g'), findsOneWidget);
    });

    testWidgets('shows an icon tile when the food has no photo', (
      tester,
    ) async {
      var deleted = 0;
      await tester.pumpWidget(
        _host(
          MealEntryCard(
            entry: _entry(),
            tint: AppColors.dark.carbs,
            onDelete: () => deleted++,
          ),
        ),
      );
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(Icons.restaurant_rounded), findsOneWidget);
      await tester.tap(find.byTooltip('Remove meal'));
      expect(deleted, 1);
    });

    testWidgets('a corrupt photo falls back to the icon tile', (tester) async {
      await tester.pumpWidget(
        _host(
          MealEntryCard(
            entry: _entry(photoDataUrl: 'data:image/png;base64,***'),
            tint: AppColors.dark.carbs,
            onDelete: () {},
          ),
        ),
      );
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Today screen', () {
    testWidgets('lists each logged food as a card and removes it on request', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = NutritionStore(enableFirebase: false);
      await store.logFood(
        food: SgFoodIdCatalog.search('Chicken Rice').first,
        mealType: MealType.lunch,
      );
      await tester.pumpWidget(
        TheWongNutritionApp(store: store, useGoogleFonts: false),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MacroRing), findsNWidgets(3));
      // A meal group with food starts closed; its header opens it.
      await tester.tap(find.text('Lunch'));
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsOneWidget);
      expect(find.text('Nothing logged yet. Tap to add.'), findsNWidgets(3));

      await tester.tap(find.byTooltip('Remove meal'));
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsNothing);
      expect(store.selectedDayMeals, isEmpty);
      expect(find.text('Nothing logged yet. Tap to add.'), findsNWidgets(4));
    });
  });
}
