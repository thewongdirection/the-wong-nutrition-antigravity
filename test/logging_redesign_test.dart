import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/data/sg_food_id_catalog.dart';
import 'package:the_wong_nutrition/main.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/food_result_card.dart';
import 'package:the_wong_nutrition/widgets/macro_split_bar.dart';

/// Records the haptics the app asks the platform for during a test.
List<String> _recordHaptics(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        calls.add(call.arguments as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return calls;
}

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.light(useGoogleFonts: false),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  group('MacroSplitBar.shares', () {
    test('splits by energy: 4 kcal/g protein and carbs, 9 kcal/g fat', () {
      final shares = MacroSplitBar.shares(proteinG: 10, carbsG: 10, fatG: 10);
      expect(shares[0], closeTo(40 / 170, 1e-9));
      expect(shares[1], closeTo(40 / 170, 1e-9));
      expect(shares[2], closeTo(90 / 170, 1e-9));
      expect(shares.reduce((a, b) => a + b), closeTo(1, 1e-9));
    });

    test('a food with no macros has no shares', () {
      expect(MacroSplitBar.shares(proteinG: 0, carbsG: 0, fatG: 0), [0, 0, 0]);
    });

    test('negative and non-finite grams count as zero', () {
      final shares = MacroSplitBar.shares(
        proteinG: -5,
        carbsG: double.nan,
        fatG: 10,
      );
      expect(shares, [0, 0, 1]);
      expect(
        MacroSplitBar.shares(proteinG: double.infinity, carbsG: 0, fatG: 0),
        [0, 0, 0],
      );
    });
  });

  group('MacroSplitBar', () {
    testWidgets('draws a visible segment for each macro, sized by its share', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 170,
            child: MacroSplitBar(proteinG: 10, carbsG: 10, fatG: 10),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final colors = AppColors.light;
      Size sizeOf(Color color) => tester.getSize(
        find.byWidgetPredicate((w) => w is ColoredBox && w.color == color),
      );
      for (final color in [colors.protein, colors.carbs, colors.fat]) {
        expect(sizeOf(color).height, 6, reason: 'segment fills the bar');
      }
      expect(sizeOf(colors.protein).width, closeTo(40, 0.5));
      expect(sizeOf(colors.carbs).width, closeTo(40, 0.5));
      expect(sizeOf(colors.fat).width, closeTo(90, 0.5));
    });

    testWidgets('announces the split and survives an empty food', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 200,
            child: MacroSplitBar(proteinG: 10, carbsG: 10, fatG: 10),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Energy from protein 24%, carbs 24%, fat 53%'),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 200,
            child: MacroSplitBar(proteinG: 0, carbsG: 0, fatG: 0),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('FoodResultCard', () {
    testWidgets('quick add logs once per tap with a haptic; a tap opens', (
      tester,
    ) async {
      final haptics = _recordHaptics(tester);
      var opened = 0;
      var added = 0;
      final item = SgFoodIdCatalog.search('Chicken Rice').first;
      await tester.pumpWidget(
        _host(
          FoodResultCard(
            item: item,
            onOpen: () => opened++,
            onQuickAdd: () => added++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(item.name), findsOneWidget);
      expect(find.byType(MacroSplitBar), findsOneWidget);

      await tester.tap(find.byTooltip('Quick add ${item.name}'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Quick add ${item.name}'));
      await tester.pumpAndSettle();
      expect(added, 2);
      expect(opened, 0);
      expect(haptics, [
        'HapticFeedbackType.lightImpact',
        'HapticFeedbackType.lightImpact',
      ]);

      await tester.tap(find.text(item.name));
      expect(opened, 1);
    });
  });

  group('The app', () {
    testWidgets(
      'changing tab gives a selection haptic; the same tab does not',
      (tester) async {
        final haptics = _recordHaptics(tester);
        final store = NutritionStore(enableFirebase: false);
        addTearDown(store.dispose);
        await tester.pumpWidget(
          TheWongNutritionApp(store: store, useGoogleFonts: false),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Log').last);
        await tester.pumpAndSettle();
        expect(haptics, ['HapticFeedbackType.selectionClick']);
        expect(find.byType(FoodResultCard), findsWidgets);

        await tester.tap(find.text('Log').last);
        await tester.pumpAndSettle();
        expect(haptics, hasLength(1));
      },
    );
  });
}
