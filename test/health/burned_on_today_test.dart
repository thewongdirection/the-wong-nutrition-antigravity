import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/main.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/health/active_energy_reader.dart';
import 'package:the_wong_nutrition/services/health/burned_calories_service.dart';
import 'package:the_wong_nutrition/services/health/calorie_budget.dart';
import 'package:the_wong_nutrition/services/health_connect_service.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/calorie_figures.dart';
import 'package:the_wong_nutrition/widgets/macro_charts.dart';
import 'package:the_wong_nutrition/widgets/motion/animated_count.dart';
import 'package:the_wong_nutrition/widgets/ring_painter.dart';

import 'fake_active_energy_reader.dart';

/// The body-measurement sync, answering at once that there is nothing to
/// sync, so a pull to refresh can be tried without the plugin.
class _NoBodySync extends HealthConnectService {
  @override
  Future<HealthSyncOutcome> syncFromGoogleHealth({
    required String ownerId,
    required UserProfile currentProfile,
    double? lastKnownWeightKg,
  }) async =>
      const HealthSyncOutcome(success: false, message: 'Nothing to sync.');
}

/// Sample figures only: the burned calories on the Today screen.
void main() {
  NutritionStore storeWith(FakeActiveEnergyReader reader) {
    final store = NutritionStore(
      enableFirebase: false,
      healthConnect: _NoBodySync(),
      activeEnergyReader: reader,
      settingsStore: MemorySettingsStore(),
    );
    addTearDown(store.dispose);
    return store;
  }

  /// A goal of 2,000 kcal that is a plain figure unless [autoAdapt] is on.
  Future<void> setGoal(NutritionStore store, {bool autoAdapt = false}) => store.saveProfile(
        UserProfile.defaults().copyWith(
          dailyCalorieGoal: 2000,
          weeklyCalorieGoal: 14000,
          healthConnectAutoAdapt: autoAdapt,
        ),
      );

  FoodItem food(double calories) => FoodItem(
        id: 'sample_food',
        name: 'Sample Bowl',
        brand: '',
        barcode: '',
        source: FoodSource.custom,
        servingLabel: '1 bowl',
        calories: calories,
        proteinG: 20,
        carbsG: 50,
        fatG: 10,
        fiberG: 0,
        sugarG: 0,
        sodiumMg: 0,
      );

  Future<void> pumpApp(
    WidgetTester tester,
    NutritionStore store, {
    Size size = const Size(412, 2400),
    double textScale = 1.0,
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(TheWongNutritionApp(store: store, useGoogleFonts: false));
    await tester.pumpAndSettle();
  }

  Finder inFigures(String text) =>
      find.descendant(of: find.byType(CalorieFigures), matching: find.text(text));

  double ringProgress(WidgetTester tester) => tester
      .widgetList<CustomPaint>(
        find.descendant(of: find.byType(CalorieRing), matching: find.byType(CustomPaint)),
      )
      .map((paint) => paint.painter)
      .whereType<RingPainter>()
      .single
      .progress;

  group('the three figures', () {
    testWidgets('eaten, burned and left are shown, with the goal unchanged', (tester) async {
      final store = storeWith(FakeActiveEnergyReader(kcal: 320));
      await setGoal(store);
      await store.logFood(food: food(600), mealType: MealType.lunch);
      await pumpApp(tester, store);

      for (final label in ['Eaten', 'Burned', 'Left']) {
        expect(inFigures(label), findsOneWidget);
      }
      expect(inFigures('600'), findsOneWidget);
      expect(inFigures('320'), findsOneWidget);
      expect(inFigures('1,720'), findsOneWidget); // 2,000 - 600 + 320
      expect(find.text('of 2,000 kcal'), findsOneWidget);
      expect(find.text('1,720 left · today'), findsOneWidget);
      expect(ringProgress(tester), closeTo(600 / 2320, 1e-6));
    });

    testWidgets('burned makes room: past the goal but inside it is not over', (tester) async {
      final store = storeWith(FakeActiveEnergyReader(kcal: 320));
      await setGoal(store);
      await store.logFood(food: food(2100), mealType: MealType.lunch);
      await pumpApp(tester, store);
      expect(find.text('220 left · today'), findsOneWidget);
      expect(inFigures('Over'), findsNothing);
    });

    testWidgets('over the goal and the burned calories: styled as over', (tester) async {
      final store = storeWith(FakeActiveEnergyReader(kcal: 320));
      await setGoal(store);
      await store.logFood(food: food(2500), mealType: MealType.lunch);
      await pumpApp(tester, store);
      expect(find.text('+180 over · today'), findsOneWidget);
      expect(inFigures('Over'), findsOneWidget);
      expect(inFigures('Left'), findsNothing);
      final colors = tester.element(find.byType(CalorieFigures)).colors;
      expect(tester.widget<Text>(inFigures('180')).style!.color, colors.danger);
      expect(ringProgress(tester), 1);
    });

    testWidgets('a goal built by auto-adapt does not get burned a second time', (tester) async {
      final store = storeWith(FakeActiveEnergyReader(kcal: 320));
      await setGoal(store, autoAdapt: true);
      await store.saveBodyMetric(
        BodyMetric(
          id: '',
          ownerId: '',
          dateKey: store.selectedDateKey,
          weightKg: 70,
          source: 'manual',
          recordedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
      final goal = store.profile.dailyCalorieGoal;
      await store.logFood(food: food(600), mealType: MealType.lunch);
      await pumpApp(tester, store);

      expect(store.goalIncludesActivity, isTrue);
      expect(inFigures('320'), findsOneWidget);
      expect(store.selectedDayBudget.left, goal - 600);
      expect(ringProgress(tester), closeTo(600 / goal, 1e-6));
      expect(find.textContaining('already allows for activity'), findsOneWidget);
    });

    testWidgets('auto-adapt switched on but never run: the goal is still a plain figure', (
      tester,
    ) async {
      final store = storeWith(FakeActiveEnergyReader(kcal: 320));
      await setGoal(store, autoAdapt: true);
      await pumpApp(tester, store);
      expect(store.goalIncludesActivity, isFalse);
      expect(find.text('2,320 left · today'), findsOneWidget);
    });

    testWidgets('the week adds up burned over the days that have a figure', (tester) async {
      final reader = FakeActiveEnergyReader(kcal: 320);
      final store = storeWith(reader);
      await setGoal(store);
      // A Wednesday, so the day before is in the same Monday..Sunday week.
      store.selectDate(DateTime(2026, 12, 16));
      await pumpApp(tester, store);
      reader.kcal = 180;
      store.selectDate(DateTime(2026, 12, 15));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Weekly'));
      await tester.pumpAndSettle();
      expect(inFigures('500'), findsOneWidget);
      expect(find.text('of 14,000 kcal'), findsOneWidget);
      expect(find.text('14,500 left · week'), findsOneWidget);
    });

    testWidgets('screen readers hear each figure as one phrase', (tester) async {
      final handle = tester.ensureSemantics();
      final store = storeWith(FakeActiveEnergyReader(kcal: 320));
      await setGoal(store);
      await store.logFood(food: food(600), mealType: MealType.lunch);
      await pumpApp(tester, store);
      expect(find.bySemanticsLabel('Eaten 600 kilocalories'), findsOneWidget);
      expect(find.bySemanticsLabel('Burned 320 kilocalories from activity'), findsOneWidget);
      expect(find.bySemanticsLabel('Left 1,720 kilocalories'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the figures count up, and change at once with reduce-motion', (tester) async {
      final store = storeWith(FakeActiveEnergyReader(kcal: 320));
      await setGoal(store);
      await pumpApp(tester, store);
      expect(
        find.descendant(of: find.byType(CalorieFigures), matching: find.byType(AnimatedCount)),
        findsNWidgets(3),
      );

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await tester.pump();
      await store.logFood(food: food(600), mealType: MealType.lunch);
      await tester.pump();
      await tester.pump();
      expect(inFigures('600'), findsOneWidget);
    });
  });

  group('when burned is not available', () {
    testWidgets('no permission: a dash, one line and a way to turn it on', (tester) async {
      final reader = FakeActiveEnergyReader(access: ActiveEnergyAccess.denied);
      final store = storeWith(reader);
      await setGoal(store);
      await pumpApp(tester, store);

      expect(inFigures('—'), findsOneWidget);
      expect(find.text('2,000 left · today'), findsOneWidget);
      // Nothing was asked on its own.
      expect(reader.requests, 0);

      final allow = find.widgetWithText(TextButton, 'Allow activity data');
      expect(tester.getSize(allow).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(allow).width, greaterThanOrEqualTo(48));
      await tester.tap(allow);
      await tester.pumpAndSettle();

      expect(reader.requests, 1);
      expect(inFigures('320'), findsOneWidget);
      expect(find.text('Allow activity data'), findsNothing);
      expect(find.text('2,320 left · today'), findsOneWidget);
    });

    testWidgets('not Android: a dash and a line, no button', (tester) async {
      final store = storeWith(FakeActiveEnergyReader(isSupported: false));
      await pumpApp(tester, store);
      expect(inFigures('—'), findsOneWidget);
      expect(find.text('Burned calories come from Health Connect on Android.'), findsOneWidget);
      expect(find.text('Allow activity data'), findsNothing);
    });

    testWidgets('a failed read is a small plain line, not an error', (tester) async {
      final store = storeWith(FakeActiveEnergyReader(kcal: null));
      await pumpApp(tester, store);
      expect(store.burned.status, BurnedStatus.failed);
      expect(find.text('Burned calories could not be read just now.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('refreshing', () {
    testWidgets('opening Today reads once; ticks inside 15 minutes read nothing', (tester) async {
      final reader = FakeActiveEnergyReader();
      final store = storeWith(reader);
      await pumpApp(tester, store);
      expect(reader.reads, hasLength(1));
      await tester.pump(const Duration(minutes: 5));
      expect(reader.reads, hasLength(1));
    });

    testWidgets('coming back to the foreground reads again', (tester) async {
      final reader = FakeActiveEnergyReader();
      final store = storeWith(reader);
      await pumpApp(tester, store);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(reader.reads, hasLength(1));
      reader.kcal = 410;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(reader.reads, hasLength(2));
      expect(inFigures('410'), findsOneWidget);
    });

    testWidgets('changing the day reads that day', (tester) async {
      final reader = FakeActiveEnergyReader();
      final store = storeWith(reader);
      await pumpApp(tester, store);
      reader.kcal = 150;
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      expect(reader.reads, hasLength(2));
      final day = store.selectedDate;
      expect(reader.reads.last, (start: day, end: DateTime(day.year, day.month, day.day + 1)));
      expect(inFigures('150'), findsOneWidget);
    });

    testWidgets('pulling down reads again', (tester) async {
      final reader = FakeActiveEnergyReader();
      final store = storeWith(reader);
      await pumpApp(tester, store, size: const Size(412, 915));
      reader.kcal = 505;
      await tester.fling(find.text('The Wong Nutrition'), const Offset(0, 400), 1200);
      await tester.pumpAndSettle();
      expect(reader.reads, hasLength(2));
      expect(inFigures('505'), findsOneWidget);
    });
  });

  group('fit', () {
    for (final brightness in Brightness.values) {
      testWidgets('320 dp wide at text scale 2.0, ${brightness.name}: nothing overflows', (
        tester,
      ) async {
        for (final reader in [
          FakeActiveEnergyReader(kcal: 9876),
          FakeActiveEnergyReader(access: ActiveEnergyAccess.denied),
        ]) {
          final store = storeWith(reader);
          await setGoal(store);
          await store.logFood(food: food(12345), mealType: MealType.lunch);
          await pumpApp(
            tester,
            store,
            size: const Size(320, 2600),
            textScale: 2.0,
            brightness: brightness,
          );
          expect(tester.takeException(), isNull);
          expect(find.byType(CalorieFigures), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('the budget shown is the one the store works out', (tester) async {
      final store = storeWith(FakeActiveEnergyReader(kcal: 320));
      await setGoal(store);
      await pumpApp(tester, store);
      final shown = tester.widget<CalorieFigures>(find.byType(CalorieFigures)).budget;
      final CalorieBudget expected = store.selectedDayBudget;
      expect(shown.left, expected.left);
      expect(shown.goal, 2000);
    });
  });
}
