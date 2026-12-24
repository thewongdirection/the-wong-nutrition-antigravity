import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/main.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';

double _channel(double v) =>
    v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b);

/// WCAG contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('AppColors contrast', () {
    for (final entry in {
      'dark': AppColors.dark,
      'light': AppColors.light,
    }.entries) {
      final c = entry.value;

      test('${entry.key}: text and graphics reach 4.5:1 on app surfaces', () {
        final foregrounds = <String, Color>{
          'textPrimary': c.textPrimary,
          'textSecondary': c.textSecondary,
          'textMuted': c.textMuted,
          'accent': c.accent,
          'protein': c.protein,
          'carbs': c.carbs,
          'fat': c.fat,
          'warning': c.warning,
          'danger': c.danger,
        };
        for (final surface in [c.background, c.surface]) {
          foregrounds.forEach((name, color) {
            expect(
              _contrast(color, surface),
              greaterThanOrEqualTo(4.5),
              reason: '$name on $surface',
            );
          });
        }
      });

      test('${entry.key}: content on filled colours reaches 4.5:1', () {
        expect(_contrast(c.onAccent, c.accent), greaterThanOrEqualTo(4.5));
        expect(_contrast(c.onProtein, c.protein), greaterThanOrEqualTo(4.5));
        expect(_contrast(c.onDanger, c.danger), greaterThanOrEqualTo(4.5));
        expect(
          _contrast(c.onAccentContainer, c.accentContainer),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(c.onProteinContainer, c.proteinContainer),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(c.onDangerContainer, c.dangerContainer),
          greaterThanOrEqualTo(4.5),
        );
      });
    }
  });

  group('AppTheme', () {
    test('each theme carries its own palette and brightness', () {
      final dark = AppTheme.dark(useGoogleFonts: false);
      final light = AppTheme.light(useGoogleFonts: false);

      expect(dark.brightness, Brightness.dark);
      expect(dark.extension<AppColors>(), same(AppColors.dark));
      expect(dark.colorScheme.primary, AppColors.dark.accent);

      expect(light.brightness, Brightness.light);
      expect(light.extension<AppColors>(), same(AppColors.light));
      expect(light.colorScheme.primary, AppColors.light.accent);
      expect(light.scaffoldBackgroundColor, AppColors.light.background);
    });

    test('lerp blends between the two palettes', () {
      final mid = AppColors.dark.lerp(AppColors.light, 0.5);
      expect(mid.background, isNot(AppColors.dark.background));
      expect(mid.background, isNot(AppColors.light.background));
      expect(AppColors.dark.lerp(null, 0.5), same(AppColors.dark));
    });
  });

  group('The app follows the phone setting', () {
    Future<AppColors> pumpWith(WidgetTester tester, Brightness brightness) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(
        TheWongNutritionApp(
          store: NutritionStore(enableFirebase: false),
          useGoogleFonts: false,
        ),
      );
      await tester.pumpAndSettle();
      return tester.element(find.text('Daily Intake')).colors;
    }

    testWidgets('light phone setting gives the light palette', (tester) async {
      expect(await pumpWith(tester, Brightness.light), same(AppColors.light));
    });

    testWidgets('dark phone setting gives the dark palette', (tester) async {
      expect(await pumpWith(tester, Brightness.dark), same(AppColors.dark));
    });

    testWidgets('switching the phone setting repaints the open screen', (
      tester,
    ) async {
      expect(await pumpWith(tester, Brightness.dark), same(AppColors.dark));
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(
        tester.element(find.text('Daily Intake')).colors,
        same(AppColors.light),
      );
      final scaffold = tester.widget<Material>(
        find.descendant(
          of: find.byType(Scaffold).first,
          matching: find.byType(Material),
        ).first,
      );
      expect(scaffold.color, AppColors.light.background);
    });
  });
}
