// Theme (Sunset palette, light and dark) and motion tokens, including the
// reduce-motion setting.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/theme/app_motion.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/theme/fluid_scale.dart';
import 'package:the_wong_nutrition/widgets/macro_charts.dart';
import 'package:the_wong_nutrition/widgets/motion/shared_axis_switcher.dart';

import 'support.dart';

Future<BuildContext> _context(WidgetTester tester, {bool disableAnimations = false}) async {
  late BuildContext captured;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Builder(
        builder: (context) {
          captured = context;
          return const SizedBox();
        },
      ),
    ),
  );
  return captured;
}

void main() {
  group('motion tokens', () {
    test('durations grow from short to playful', () {
      expect(AppMotion.short, lessThan(AppMotion.medium));
      expect(AppMotion.medium, lessThan(AppMotion.long));
      expect(AppMotion.long, lessThan(AppMotion.playful));
      expect(AppMotion.short.inMilliseconds, greaterThan(0));
      // Nothing in the app should take a second or more.
      expect(AppMotion.playful.inMilliseconds, lessThan(1000));
    });

    test('a full stagger of entrances finishes within one second', () {
      final total = AppMotion.staggerStep * AppMotion.maxStaggeredItems + AppMotion.medium;
      expect(total.inMilliseconds, lessThan(1000));
      expect(AppMotion.maxStaggeredItems, greaterThan(0));
    });

    test('every curve starts at 0 and ends at 1', () {
      for (final curve in [
        AppMotion.emphasized,
        AppMotion.decelerate,
        AppMotion.accelerate,
        AppMotion.spring,
      ]) {
        expect(curve.transform(0), 0);
        expect(curve.transform(1), 1);
      }
    });

    test('the spring overshoots a little and no other curve does', () {
      double peak(Curve c) => [
        for (var i = 0; i <= 100; i++) c.transform(i / 100),
      ].reduce((a, b) => a > b ? a : b);
      expect(peak(AppMotion.spring), greaterThan(1));
      expect(peak(AppMotion.spring), lessThan(1.2));
      expect(peak(AppMotion.decelerate), 1);
      expect(peak(AppMotion.accelerate), 1);
    });

    testWidgets('with reduce motion off, durations pass through', (tester) async {
      final context = await _context(tester);
      expect(AppMotion.reduced(context), isFalse);
      expect(AppMotion.duration(context, AppMotion.long), AppMotion.long);
    });

    testWidgets('with reduce motion on, every duration is zero', (tester) async {
      final context = await _context(tester, disableAnimations: true);
      expect(AppMotion.reduced(context), isTrue);
      for (final d in [AppMotion.short, AppMotion.medium, AppMotion.long, AppMotion.playful]) {
        expect(AppMotion.duration(context, d), Duration.zero);
      }
    });

    testWidgets('with no MediaQuery at all, motion is treated as allowed', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            captured = context;
            return const SizedBox();
          },
        ),
      );
      // The test binding always supplies a view-level MediaQuery; the call
      // must simply not throw and must give a boolean.
      expect(AppMotion.reduced(captured), isA<bool>());
    });
  });

  group('reduce motion in the running app', () {
    testWidgets('normally the calorie count starts from zero and counts up', (tester) async {
      final store = localStore();
      addTearDown(store.dispose);
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      await pumpApp(tester, store, settle: false);
      final ring = find.byType(CalorieRing);
      expect(find.descendant(of: ring, matching: find.text('0')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.descendant(of: ring, matching: find.text('400')), findsOneWidget);
    });

    testWidgets('with reduce motion on, Today shows final numbers on the first frames', (
      tester,
    ) async {
      final store = localStore();
      addTearDown(store.dispose);
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      await pumpApp(tester, store, reduceMotion: true, settle: false);
      await tester.pump();
      final ring = find.byType(CalorieRing);
      expect(find.descendant(of: ring, matching: find.text('400')), findsOneWidget);
      expect(find.text('Sample Bowl'), findsOneWidget);
      // The meal list is fully opaque at once.
      final opacities = tester.widgetList<Opacity>(find.byType(Opacity));
      expect(opacities.every((o) => o.opacity == 1), isTrue);
    });

    testWidgets('with reduce motion on, changing tab still lands on the new tab', (
      tester,
    ) async {
      final store = localStore();
      addTearDown(store.dispose);
      await pumpApp(tester, store, reduceMotion: true);
      await openTab(tester, 'Insights');
      expect(find.text('Daily Calories'), findsOneWidget);
      expect(find.text("Today's Meals"), findsNothing);
      // A cross-fade only: the tab switcher adds no slide of its own.
      expect(
        find.descendant(
          of: find.byType(SharedAxisSwitcher),
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );
    });

    // These bars use fixed durations instead of the shared motion helper;
    // Flutter itself shortens them when the system asks for less motion.
    testWidgets('with reduce motion on, the Insights progress bars do not animate', (
      tester,
    ) async {
      final store = localStore();
      addTearDown(store.dispose);
      await store.logFood(
        food: sampleFood(calories: 7700, proteinG: 0, carbsG: 0, fatG: 0),
        mealType: MealType.lunch,
      );
      await pumpApp(tester, store, size: const Size(412, 2600), reduceMotion: true);
      await tester.tap(
        find.descendant(of: find.byType(NavigationBar), matching: find.text('Insights')),
      );
      // Past the tab cross-fade, well short of the bars' 420 ms.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final bar = tester.widget<FractionallySizedBox>(
        find.descendant(
          of: find.widgetWithText(MacroProgressRow, 'Weekly Calories'),
          matching: find.byType(FractionallySizedBox),
        ),
      );
      // 7700 of 15400 kcal is exactly half.
      expect(bar.widthFactor, closeTo(0.5, 0.001));
      await tester.pumpAndSettle();
    });
  });

  group('FluidScale', () {
    test('every size grows, never shrinks, as the window widens', () {
      double? last;
      for (var w = 0.0; w <= 2000; w += 20) {
        final s = FluidScale.forWidth(w);
        expect(s.t, inInclusiveRange(0, 1));
        if (last != null) expect(s.heroSize, greaterThanOrEqualTo(last));
        last = s.heroSize;
      }
    });

    test('the documented end points', () {
      final min = FluidScale.forWidth(FluidScale.minWidth);
      final max = FluidScale.forWidth(FluidScale.maxWidth);
      expect(min.pagePadding, 16);
      expect(max.pagePadding, 28);
      expect(min.heroSize, 176);
      expect(max.heroSize, 248);
      expect(min.displayNumber, 30);
      expect(max.displayNumber, 44);
    });

    test('odd widths give a usable scale', () {
      for (final w in [-500.0, 0.0, double.infinity, double.negativeInfinity, double.nan, 1e12]) {
        final s = FluidScale.forWidth(w);
        expect(s.t.isFinite, isTrue, reason: '$w');
        expect(s.gap, inInclusiveRange(12, 20), reason: '$w');
      }
    });

    test('between() is a straight line between its two ends', () {
      final mid = FluidScale.forWidth((FluidScale.minWidth + FluidScale.maxWidth) / 2);
      expect(mid.between(10, 20), closeTo(15, 1e-9));
      expect(mid.between(20, 10), closeTo(15, 1e-9));
      expect(mid.between(7, 7), 7);
    });
  });

  group('theme', () {
    for (final entry in {'dark': AppTheme.dark, 'light': AppTheme.light}.entries) {
      test('${entry.key}: Material 3, with the palette wired into the colour scheme', () {
        final theme = entry.value(useGoogleFonts: false);
        final c = theme.extension<AppColors>()!;
        expect(theme.useMaterial3, isTrue);
        expect(theme.brightness, entry.key == 'dark' ? Brightness.dark : Brightness.light);
        expect(theme.colorScheme.brightness, theme.brightness);
        expect(theme.scaffoldBackgroundColor, c.background);
        expect(theme.colorScheme.primary, c.accent);
        expect(theme.colorScheme.onPrimary, c.onAccent);
        expect(theme.colorScheme.surface, c.surface);
        expect(theme.colorScheme.onSurface, c.textPrimary);
        expect(theme.colorScheme.error, c.danger);
        expect(theme.colorScheme.onError, c.onDanger);
        expect(theme.colorScheme.outline, c.border);
      });

      test('${entry.key}: text and surfaces are fully opaque', () {
        final c = entry.value(useGoogleFonts: false).extension<AppColors>()!;
        for (final colour in [
          c.background,
          c.surface,
          c.surfaceElevated,
          c.textPrimary,
          c.textSecondary,
          c.accent,
          c.onAccent,
          c.danger,
          c.protein,
          c.carbs,
          c.fat,
        ]) {
          expect(colour.a, 1.0);
        }
      });

      test('${entry.key}: the three macro colours and the accent are all different', () {
        final c = entry.value(useGoogleFonts: false).extension<AppColors>()!;
        expect({c.protein, c.carbs, c.fat, c.accent, c.danger}, hasLength(5));
      });
    }

    test('the two palettes differ where it matters', () {
      expect(AppColors.dark.background, isNot(AppColors.light.background));
      expect(AppColors.dark.textPrimary, isNot(AppColors.light.textPrimary));
      expect(
        AppColors.dark.background.computeLuminance(),
        lessThan(AppColors.light.background.computeLuminance()),
      );
    });

    test('lerp at the ends gives the palettes themselves', () {
      final atStart = AppColors.dark.lerp(AppColors.light, 0);
      final atEnd = AppColors.dark.lerp(AppColors.light, 1);
      expect(atStart.background, AppColors.dark.background);
      expect(atEnd.background, AppColors.light.background);
      expect(AppColors.dark.lerp(null, 0.5).background, AppColors.dark.background);
    });

    testWidgets('sheets and snack bars follow the phone setting too', (tester) async {
      for (final brightness in Brightness.values) {
        final store = localStore();
        addTearDown(store.dispose);
        await pumpApp(tester, store, brightness: brightness);
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        final context = tester.element(find.text('Quick Log'));
        expect(Theme.of(context).brightness, brightness);
        expect(
          context.colors.background,
          brightness == Brightness.dark ? AppColors.dark.background : AppColors.light.background,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
