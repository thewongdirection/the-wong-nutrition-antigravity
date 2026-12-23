import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/main.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

void main() {
  testWidgets('Full UI smoke on 360dp phone viewport: Today, Daily/Weekly, Water, SG FoodID, Exceeded Alert, Insights & Profile', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = NutritionStore(enableFirebase: false);
    await store.saveProfile(
      UserProfile.defaults().copyWith(
        dailyCalorieGoal: 1000,
        weeklyCalorieGoal: 7000,
        alertOnCaloriesExceeded: true,
      ),
    );

    await tester.pumpWidget(
      TheWongNutritionApp(store: store, useGoogleFonts: false),
    );
    await tester.pumpAndSettle();

    // 1. Today screen renders cleanly with no overflow
    expect(find.text('The Wong Nutrition'), findsOneWidget);
    expect(find.text('Daily Intake'), findsOneWidget);

    // 2. Toggle Daily -> Weekly budget in 1 tap
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    expect(find.text('Weekly Budget'), findsOneWidget);

    await tester.tap(find.text('Daily'));
    await tester.pumpAndSettle();

    // 3. Open Quick Log FAB sheet cleanly with zero overflow, then dismiss
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Quick Log'), findsOneWidget);
    await tester.tap(find.text('Add 250 ml Water'));
    await tester.pumpAndSettle();
    expect(store.selectedDayWaterMl, 250);

    // Scroll water card clear of FAB and add another 250 ml directly
    await tester.drag(find.byType(ListView).first, const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add 250 ml water'));
    await tester.pumpAndSettle();
    expect(store.selectedDayWaterMl, 500);

    // 4. Navigate to Log tab and 1-tap log an SG FoodID dish
    await tester.tap(find.text('Log'));
    await tester.pumpAndSettle();
    expect(find.text('Log Meal'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Chicken Rice');
    await tester.pumpAndSettle();
    expect(find.textContaining('Hainanese Chicken Rice'), findsWidgets);

    // Tap quick-add twice to exceed the 1000 kcal daily limit (2 * 525 = 1050 kcal)
    final addBtn = find
        .byWidgetPredicate(
          (w) => w is IconButton && (w.tooltip?.startsWith('Quick add ') ?? false),
        )
        .first;
    await tester.ensureVisible(addBtn);
    await tester.pumpAndSettle();
    await tester.tap(addBtn);
    await tester.pumpAndSettle();
    await tester.tap(addBtn);
    await tester.pumpAndSettle();

    expect(store.selectedDayTotals.calories, greaterThan(1000));
    expect(
      store.activeAlerts.any((a) => a.scope == 'daily' && a.severity == 'exceeded'),
      isTrue,
    );

    // 5. Return to Today and confirm alert banner is visible
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Daily Calories target exceeded'), findsWidgets);

    // 6. Insights tab renders Health Connect & Weekly Macro Targets
    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
    expect(find.text('Daily Calories'), findsOneWidget);
    expect(find.text('Weekly Macro Targets'), findsOneWidget);

    // 7. Profile tab renders Daily & Weekly Target editor & AI Connection
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Profile & Goals'), findsOneWidget);
    expect(find.text('Fitness Goal & Health Connect'), findsOneWidget);
  });
}
