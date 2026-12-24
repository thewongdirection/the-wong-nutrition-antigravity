// Profile screen: account card, goal mode, daily and weekly targets, alert
// settings, reminder, the Gemini key sheet and the AI connection card.
// No key in this file is real.
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

const _tall = Size(412, 4200);

NutritionStore _store({http.Client? visionClient, LocalSecretStore? secrets}) {
  final store = localStore(visionClient: visionClient, secrets: secrets);
  addTearDown(store.dispose);
  return store;
}

Future<void> _openProfile(WidgetTester tester, NutritionStore store, {Size size = _tall}) async {
  await pumpApp(tester, store, size: size);
  await openTab(tester, 'Profile');
}

Finder _field(String label) => find.widgetWithText(TextField, label);

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.text('Save Daily & Weekly Goals').last);
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).controller!.text;

void main() {
  group('first view', () {
    testWidgets('signed out: cloud sync is off and sign-in is offered', (tester) async {
      await _openProfile(tester, _store());
      expect(find.text('Profile & Goals'), findsOneWidget);
      expect(find.text('Cloud Sync Off'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Sign In'), findsOneWidget);
      expect(find.text('Sign Out'), findsNothing);
      expect(find.text('Sign In to Generate AI Connection Token'), findsOneWidget);
    });

    testWidgets('the form shows the current goals', (tester) async {
      final store = _store();
      await store.saveProfile(
        store.profile.copyWith(
          targetWeightKg: 68.25,
          dailyCalorieGoal: 2450,
          dailyProteinGoal: 150,
          dailyCarbsGoal: 300,
          dailyFatGoal: 80,
          dailyWaterMlGoal: 3000,
          dailyStepsGoal: 12000,
        ),
      );
      await _openProfile(tester, store);
      expect(_text(tester, 'Target Weight (kg)'), '68.3');
      expect(_text(tester, 'Calories (kcal)'), '2450');
      expect(_text(tester, 'Protein (g)'), '150');
      expect(_text(tester, 'Carbs (g)'), '300');
      expect(_text(tester, 'Fat (g)'), '80');
      expect(_text(tester, 'Water (ml)'), '3000');
      expect(_text(tester, 'Daily Steps Goal'), '12000');
    });

    testWidgets('credits the data sources', (tester) async {
      await _openProfile(tester, _store());
      expect(find.text('Nutrition Data Sources'), findsOneWidget);
      expect(find.textContaining('Health Promotion Board'), findsOneWidget);
      expect(find.textContaining('Open Food Facts (ODbL)'), findsOneWidget);
      expect(find.textContaining('read-only'), findsOneWidget);
    });

    testWidgets('signed-out buttons that need an account are harmless', (tester) async {
      final store = _store();
      await _openProfile(tester, store);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign In to Generate AI Connection Token'));
      await tester.pumpAndSettle();
      expect(store.isSignedIn, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('saving goals', () {
    testWidgets('saves daily goals and keeps weekly at seven times daily', (tester) async {
      final store = _store();
      await _openProfile(tester, store);
      await tester.enterText(_field('Calories (kcal)'), '1800');
      await tester.enterText(_field('Protein (g)'), '140');
      await tester.enterText(_field('Carbs (g)'), '180');
      await tester.enterText(_field('Fat (g)'), '60');
      await tester.enterText(_field('Water (ml)'), '3200');
      await tester.enterText(_field('Daily Steps Goal'), '8000');
      await tester.enterText(_field('Target Weight (kg)'), '64.5');
      await _save(tester);

      final p = store.profile;
      expect(p.dailyCalorieGoal, 1800);
      expect(p.dailyProteinGoal, 140);
      expect(p.dailyCarbsGoal, 180);
      expect(p.dailyFatGoal, 60);
      expect(p.dailyWaterMlGoal, 3200);
      expect(p.dailyStepsGoal, 8000);
      expect(p.targetWeightKg, 64.5);
      expect(p.weeklyCalorieGoal, 12600);
      expect(p.weeklyProteinGoal, 980);
      expect(p.weeklyCarbsGoal, 1260);
      expect(p.weeklyFatGoal, 420);
      expect(find.text('Daily & weekly targets saved and synced.'), findsOneWidget);
    });

    testWidgets('saved goals show on Today straight away', (tester) async {
      final store = _store();
      await _openProfile(tester, store);
      await tester.enterText(_field('Calories (kcal)'), '1800');
      await _save(tester);
      await openTab(tester, 'Today');
      expect(find.text('of 1,800 kcal'), findsOneWidget);
    });

    testWidgets('saving without changes changes nothing but the timestamp', (tester) async {
      final store = _store();
      final before = store.profile.toMap()..remove('updatedAt');
      await _openProfile(tester, store);
      await _save(tester);
      final after = store.profile.toMap()..remove('updatedAt');
      expect(after, before);
    });

    testWidgets('a custom weekly budget is saved once the link is switched off', (tester) async {
      final store = _store();
      await _openProfile(tester, store);
      expect(find.text('Custom Weekly Budget'), findsNothing);
      await tester.tap(find.text('Auto-link Weekly = 7 × Daily'));
      await tester.pumpAndSettle();
      expect(find.text('Custom Weekly Budget'), findsOneWidget);
      await tester.enterText(_field('Weekly Calories'), '16000');
      await tester.enterText(_field('Weekly Protein (g)'), '1000');
      await tester.enterText(_field('Weekly Carbs (g)'), '1700');
      await tester.enterText(_field('Weekly Fat (g)'), '500');
      await _save(tester);
      final p = store.profile;
      expect(p.dailyCalorieGoal, 2200);
      expect(p.weeklyCalorieGoal, 16000);
      expect(p.weeklyProteinGoal, 1000);
      expect(p.weeklyCarbsGoal, 1700);
      expect(p.weeklyFatGoal, 500);
    });

    testWidgets('switching the link back on returns weekly to seven times daily', (tester) async {
      final store = _store();
      await store.saveProfile(store.profile.copyWith(weeklyCalorieGoal: 16000));
      await _openProfile(tester, store);
      expect(find.text('Custom Weekly Budget'), findsOneWidget);
      await tester.tap(find.text('Auto-link Weekly = 7 × Daily'));
      await tester.pumpAndSettle();
      await _save(tester);
      expect(store.profile.weeklyCalorieGoal, 15400);
    });

    testWidgets('each fitness goal can be chosen and saved', (tester) async {
      for (final mode in FitnessGoalMode.values) {
        final store = _store();
        await _openProfile(tester, store);
        await tester.tap(find.widgetWithText(ChoiceChip, mode.label));
        await tester.pumpAndSettle();
        await _save(tester);
        expect(store.profile.fitnessGoalMode, mode);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a double tap on Save saves once', (tester) async {
      final store = _store();
      var notifications = 0;
      await _openProfile(tester, store);
      store.addListener(() => notifications++);
      final save = find.text('Save Daily & Weekly Goals').last;
      await tester.tap(save);
      await tester.tap(save, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(notifications, lessThanOrEqualTo(2));
      expect(find.text('Daily & weekly targets saved and synced.'), findsOneWidget);
    });

    // BUG: the form decides "weekly is linked to daily" from calories alone.
    // A profile whose weekly calories are 7 x daily but whose weekly protein
    // (or carbs, or fat) was set by hand opens as "linked", hides the weekly
    // fields, and the next Save overwrites the custom weekly values.
    testWidgets('saving does not overwrite a custom weekly protein budget', (tester) async {
      final store = _store();
      await store.saveProfile(store.profile.copyWith(weeklyProteinGoal: 1000));
      await _openProfile(tester, store);
      await _save(tester);
      expect(store.profile.weeklyProteinGoal, 1000);
    });

    // BUG: a number the form cannot read as a whole number (a decimal, or a
    // thousands separator) is silently replaced by the built-in default and
    // reported as saved. Typing 1850.5 with a goal of 2000 saves 2200.
    testWidgets('a calorie goal typed with a decimal is not replaced by an unrelated default', (
      tester,
    ) async {
      final store = _store();
      await store.saveProfile(
        store.profile.copyWith(dailyCalorieGoal: 2000, weeklyCalorieGoal: 14000),
      );
      await _openProfile(tester, store);
      await tester.enterText(_field('Calories (kcal)'), '1850.5');
      await _save(tester);
      // Either round what was typed or keep the old goal: not 2200.
      expect(store.profile.dailyCalorieGoal, isIn([1850, 1851, 2000]));
    });

    // BUG: with cloud sync off the form's numbers are saved without the
    // documented bounds, so a goal of zero or a negative goal is accepted
    // and shown (the cloud copy would be clamped to 800..10000).
    testWidgets('a calorie goal outside 800..10000 is not saved as typed', (tester) async {
      final store = _store();
      await _openProfile(tester, store);
      await tester.enterText(_field('Calories (kcal)'), '-500');
      await _save(tester);
      expect(store.profile.dailyCalorieGoal, inInclusiveRange(800, 10000));
    });
  });

  group('alert settings', () {
    testWidgets('each switch is saved', (tester) async {
      final store = _store();
      await _openProfile(tester, store);
      for (final title in [
        'Alert when Calories exceeded',
        'Alert when Protein exceeded',
        'Alert when Carbs exceeded',
        'Alert when Fat exceeded',
        'Monitor Weekly Macro Budgets',
        'Auto-adapt targets from Health Connect',
      ]) {
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
      }
      await _save(tester);
      final p = store.profile;
      expect(p.alertOnCaloriesExceeded, isFalse);
      expect(p.alertOnProteinExceeded, isTrue);
      expect(p.alertOnCarbsExceeded, isFalse);
      expect(p.alertOnFatExceeded, isFalse);
      expect(p.alertOnWeeklyExceeded, isFalse);
      expect(p.healthConnectAutoAdapt, isFalse);
    });

    testWidgets('switches changed but not saved do not change the profile', (tester) async {
      final store = _store();
      await _openProfile(tester, store);
      await tester.tap(find.text('Alert when Calories exceeded'));
      await tester.pumpAndSettle();
      expect(store.profile.alertOnCaloriesExceeded, isTrue);
    });

    testWidgets('the warning threshold shows its value and stays within 70 to 100', (
      tester,
    ) async {
      final store = _store();
      await _openProfile(tester, store);
      expect(find.text('90%'), findsOneWidget);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.min, 70);
      expect(slider.max, 100);
      await tester.drag(find.byType(Slider), const Offset(-1000, 0));
      await tester.pumpAndSettle();
      expect(find.text('70%'), findsOneWidget);
      await _save(tester);
      expect(store.profile.warningThresholdPct, 70);

      await tester.drag(find.byType(Slider), const Offset(1000, 0));
      await tester.pumpAndSettle();
      await _save(tester);
      expect(store.profile.warningThresholdPct, 100);
    });

    testWidgets('turning the reminder off hides its hour and test button, and is saved', (
      tester,
    ) async {
      final store = _store();
      await _openProfile(tester, store);
      expect(find.text('Daily Check-In Reminder (20:00)'), findsOneWidget);
      expect(find.text('Test Alert'), findsOneWidget);
      await tester.tap(find.text('Daily Check-In Reminder (20:00)'));
      await tester.pumpAndSettle();
      expect(find.text('Test Alert'), findsNothing);
      expect(find.text('Reminder Hour:'), findsNothing);
      await _save(tester);
      expect(store.profile.reminderEnabled, isFalse);
    });

    testWidgets('the reminder hour can be changed and saved', (tester) async {
      final store = _store();
      await _openProfile(tester, store);
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('07:00').last);
      await tester.pumpAndSettle();
      expect(find.text('Daily Check-In Reminder (07:00)'), findsOneWidget);
      await _save(tester);
      expect(store.profile.reminderHour, 7);
    });

    testWidgets('Test Alert reports that a test reminder went out', (tester) async {
      await _openProfile(tester, _store());
      await tester.tap(find.text('Test Alert'));
      await tester.pump();
      for (var i = 0; i < 20 && find.text('Test reminder notification dispatched.').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      expect(find.text('Test reminder notification dispatched.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Gemini key sheet', () {
    Future<void> openSheet(WidgetTester tester, {String button = 'Configure'}) async {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(find.text('AI Meal Photo Vision (Gemini)'), findsOneWidget);
    }

    Finder keyField() => _field('Gemini API Key (optional)');

    testWidgets('with no key, the card says so and there is no Clear button', (tester) async {
      await _openProfile(tester, _store());
      expect(find.text('AI Meal Photo Vision: Smart Visual (Add Gemini Key)'), findsOneWidget);
      await openSheet(tester);
      expect(find.text('Clear Key'), findsNothing);
      expect(find.text('Save Key'), findsOneWidget);
    });

    testWidgets('the key is hidden as typed and can be shown and hidden again', (tester) async {
      await _openProfile(tester, _store());
      await openSheet(tester);
      expect(tester.widget<TextField>(keyField()).obscureText, isTrue);
      expect(tester.widget<TextField>(keyField()).autocorrect, isFalse);
      expect(tester.widget<TextField>(keyField()).enableSuggestions, isFalse);
      await tester.tap(find.byTooltip('Show key'));
      await tester.pump();
      expect(tester.widget<TextField>(keyField()).obscureText, isFalse);
      await tester.tap(find.byTooltip('Hide key'));
      await tester.pump();
      expect(tester.widget<TextField>(keyField()).obscureText, isTrue);
    });

    testWidgets('saving a key stores it on the device and updates the card', (tester) async {
      final secrets = MemorySecretStore();
      final store = _store(secrets: secrets);
      await _openProfile(tester, store);
      await openSheet(tester);
      await tester.enterText(keyField(), '  $fakeKey  ');
      await tester.tap(find.text('Save Key'));
      await tester.pumpAndSettle();

      expect(await secrets.readGeminiKey(), fakeKey);
      expect(store.photoAnalyzer.hasUserGeminiKey, isTrue);
      expect(find.textContaining('saved securely on this device'), findsOneWidget);
      expect(find.text('AI Meal Photo Vision: Gemini Key Saved on Device'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      // The key itself is not written anywhere on the Profile screen.
      expect(find.textContaining(fakeKey), findsNothing);
      expect(store.profile.toMap().toString(), isNot(contains(fakeKey)));
    });

    testWidgets('a key with a space inside is refused and nothing is stored', (tester) async {
      final secrets = MemorySecretStore();
      final store = _store(secrets: secrets);
      await _openProfile(tester, store);
      await openSheet(tester);
      await tester.enterText(keyField(), 'not a valid key');
      await tester.tap(find.text('Save Key'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Invalid API key format'), findsOneWidget);
      expect(await secrets.readGeminiKey(), '');
      expect(store.photoAnalyzer.hasUserGeminiKey, isFalse);
    });

    testWidgets('Clear Key removes a saved key from memory and the device', (tester) async {
      final secrets = MemorySecretStore(fakeKey);
      final store = _store(secrets: secrets);
      await store.initialize();
      await _openProfile(tester, store);
      await openSheet(tester, button: 'Update');
      await tester.tap(find.text('Clear Key'));
      await tester.pumpAndSettle();
      expect(await secrets.readGeminiKey(), '');
      expect(store.photoAnalyzer.hasUserGeminiKey, isFalse);
      expect(find.textContaining('Cleared saved Gemini Vision key'), findsOneWidget);
      expect(find.text('Configure'), findsOneWidget);
    });

    testWidgets('saving an empty field clears a saved key', (tester) async {
      final secrets = MemorySecretStore(fakeKey);
      final store = _store(secrets: secrets);
      await store.initialize();
      await _openProfile(tester, store);
      await openSheet(tester, button: 'Update');
      await tester.enterText(keyField(), '');
      await tester.tap(find.text('Save Key'));
      await tester.pumpAndSettle();
      expect(await secrets.readGeminiKey(), '');
    });

    testWidgets('closing the sheet without saving keeps the saved key', (tester) async {
      final secrets = MemorySecretStore(fakeKey);
      final store = _store(secrets: secrets);
      await store.initialize();
      await _openProfile(tester, store, size: const Size(412, 915));
      await tester.ensureVisible(find.text('Update'));
      await tester.pumpAndSettle();
      await openSheet(tester, button: 'Update');
      await tester.enterText(keyField(), 'something-else-not-real');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(await secrets.readGeminiKey(), fakeKey);
      expect(store.photoAnalyzer.userGeminiApiKey, fakeKey);
    });

    testWidgets('Test Gemini Key shows success, and the result clears when the key is edited', (
      tester,
    ) async {
      final client = MockClient((_) async => http.Response('{"candidates":[]}', 200));
      final store = _store(visionClient: client);
      await _openProfile(tester, store);
      await openSheet(tester);
      await tester.enterText(keyField(), fakeKey);
      await tester.tap(find.text('Test Gemini Key'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Connected! Gemini Vision ready'), findsOneWidget);
      // Testing does not save.
      expect(store.photoAnalyzer.hasUserGeminiKey, isFalse);

      await tester.enterText(keyField(), '${fakeKey}x');
      await tester.pump();
      expect(find.textContaining('Connected!'), findsNothing);
    });

    testWidgets('Test Gemini Key shows the reason when the key is rejected or malformed', (
      tester,
    ) async {
      final client = MockClient((_) async => http.Response('', 403));
      await _openProfile(tester, _store(visionClient: client));
      await openSheet(tester);
      await tester.enterText(keyField(), fakeKey);
      await tester.tap(find.text('Test Gemini Key'));
      await tester.pumpAndSettle();
      expect(find.textContaining('HTTP 403'), findsOneWidget);

      await tester.enterText(keyField(), 'two words');
      await tester.tap(find.text('Test Gemini Key'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Invalid API key format'), findsOneWidget);
    });
  });

  group('wide window', () {
    testWidgets('on a tablet the Save button is also offered at the top', (tester) async {
      final store = _store();
      await _openProfile(tester, store, size: const Size(1280, 2400));
      expect(find.text('Save Daily & Weekly Goals'), findsNWidgets(2));
      await tester.tap(find.text('Save Daily & Weekly Goals').first);
      await tester.pumpAndSettle();
      expect(find.text('Daily & weekly targets saved and synced.'), findsOneWidget);
    });
  });
}
