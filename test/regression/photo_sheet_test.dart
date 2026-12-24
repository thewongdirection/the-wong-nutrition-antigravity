// Meal photo sheet: manual entry, clamping, suggestions, portions, the
// analysis badge for each tier, and what happens with no camera plugin.
// Photos are generated in code. Real capture needs a device.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/meal_photo_sheet.dart';

import 'support.dart';

typedef _Result = ({List<MacroAlert> alerts, MealType mealType});

NutritionStore _store({http.Client? visionClient, String key = ''}) {
  final store = localStore(
    visionClient: visionClient,
    secrets: MemorySecretStore(key),
  );
  addTearDown(store.dispose);
  return store;
}

/// Hosts the sheet the way the app does, and keeps what it returns.
class _Host extends StatefulWidget {
  const _Host({required this.store, this.photo, this.hint = ''});
  final NutritionStore store;
  final Uint8List? photo;
  final String hint;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  _Result? result;
  bool closed = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: FilledButton(
        onPressed: () async {
          final r = await showModalBottomSheet<_Result>(
            context: context,
            isScrollControlled: true,
            builder: (_) => MealPhotoSheet(
              store: widget.store,
              initialMealType: MealType.lunch,
              initialPhotoBytes: widget.photo,
              initialPhotoHint: widget.hint,
            ),
          );
          setState(() {
            result = r;
            closed = true;
          });
        },
        child: const Text('open'),
      ),
    ),
  );
}

Future<_HostState> _open(
  WidgetTester tester,
  NutritionStore store, {
  Uint8List? photo,
  String hint = '',
}) async {
  setWindow(tester, const Size(412, 2200));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(useGoogleFonts: false),
      home: _Host(store: store, photo: photo, hint: hint),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return tester.state<_HostState>(find.byType(_Host));
}

/// Lets the background thumbnail work and the image decode finish.
Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  await tester.pump();
  for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextField, label);
const _dishLabel = 'Identified Dish (editable · HPB SG FoodID)';

void main() {
  group('without a photo', () {
    testWidgets('offers camera and gallery and a form that can be filled by hand', (
      tester,
    ) async {
      await _open(tester, _store());
      expect(find.text('Snap & Analyze Meal Photo'), findsOneWidget);
      expect(find.text('Take Photo'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);
      expect(_field(_dishLabel), findsOneWidget);
      for (final m in ['0.5x', '1.0x', '1.5x', '2.0x']) {
        expect(find.widgetWithText(ChoiceChip, m), findsOneWidget);
      }
      expect(find.byType(ActionChip), findsNWidgets(6));
    });

    testWidgets('logs what was typed as a photo-sourced entry and returns the meal', (
      tester,
    ) async {
      final store = _store();
      final host = await _open(tester, store);
      await tester.enterText(_field(_dishLabel), 'Home Curry');
      await tester.enterText(_field('Calories (kcal)'), '640');
      await tester.enterText(_field('Protein (g)'), '32');
      await tester.enterText(_field('Carbs (g)'), '70');
      await tester.enterText(_field('Fat (g)'), '22');
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Dinner'));
      await tester.pump();
      await tester.tap(find.text('Log 640 kcal to Dinner'));
      await tester.pumpAndSettle();

      final e = store.selectedDayMeals.single;
      expect(e.foodName, 'Home Curry');
      expect(e.mealType, MealType.dinner);
      expect(e.source, FoodSource.photo);
      expect(e.photoDataUrl, '');
      expect(e.calories, 640);
      expect(e.proteinG, 32);
      expect(e.carbsG, 70);
      expect(e.fatG, 22);
      expect(host.closed, isTrue);
      expect(host.result!.mealType, MealType.dinner);
    });

    testWidgets('numbers are clamped: too big, negative and not a number', (tester) async {
      final store = _store();
      await _open(tester, store);
      await tester.enterText(_field(_dishLabel), 'Edge Meal');
      await tester.enterText(_field('Calories (kcal)'), '999999');
      await tester.enterText(_field('Protein (g)'), '-5');
      await tester.enterText(_field('Carbs (g)'), 'abc');
      await tester.enterText(_field('Fat (g)'), '5000');
      await tester.pump();
      await tester.tap(find.textContaining('kcal to Lunch'));
      await tester.pumpAndSettle();
      final e = store.selectedDayMeals.single;
      expect(e.calories, 10000);
      expect(e.proteinG, 0);
      expect(e.carbsG, 0);
      expect(e.fatG, 1000);
    });

    testWidgets('an empty name is logged as "Photo Meal"', (tester) async {
      final store = _store();
      await _open(tester, store);
      await tester.enterText(_field(_dishLabel), '   ');
      await tester.pump();
      await tester.tap(find.textContaining('kcal to Lunch'));
      await tester.pumpAndSettle();
      expect(store.selectedDayMeals.single.foodName, 'Photo Meal');
    });

    testWidgets('portion scales what is logged', (tester) async {
      final store = _store();
      await _open(tester, store);
      await tester.enterText(_field('Calories (kcal)'), '400');
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, '1.5x'));
      await tester.pump();
      expect(find.text('Log 600 kcal to Lunch'), findsOneWidget);
      await tester.tap(find.text('Log 600 kcal to Lunch'));
      await tester.pumpAndSettle();
      expect(store.selectedDayMeals.single.calories, 600);
      expect(store.selectedDayMeals.single.servings, 1.5);
    });

    testWidgets('typing a dish name offers matching catalog dishes; tapping one fills the form', (
      tester,
    ) async {
      final store = _store();
      await _open(tester, store);
      await tester.enterText(_field(_dishLabel), 'laksa');
      await tester.pump();
      final chips = tester.widgetList<ActionChip>(find.byType(ActionChip)).toList();
      expect(chips, isNotEmpty);
      final firstLabel = ((chips.first.label as Text).data)!;
      expect(firstLabel.toLowerCase(), contains('laksa'));

      await tester.tap(find.byType(ActionChip).first);
      await tester.pump();
      final kcal = int.parse(firstLabel.split('·').last.trim());
      expect(find.text('Log $kcal kcal to Lunch'), findsOneWidget);
    });

    testWidgets('a name with no catalog match keeps six suggestions on offer', (tester) async {
      await _open(tester, _store());
      await tester.enterText(_field(_dishLabel), 'zzzzqqqq 🍕');
      await tester.pump();
      expect(find.byType(ActionChip), findsNWidgets(6));
      expect(tester.takeException(), isNull);
    });

    testWidgets('closing the sheet logs nothing and returns nothing', (tester) async {
      final store = _store();
      setWindow(tester, const Size(412, 915));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(useGoogleFonts: false),
          home: _Host(store: store),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      final host = tester.state<_HostState>(find.byType(_Host));
      expect(host.closed, isTrue);
      expect(host.result, isNull);
      expect(store.allMeals, isEmpty);
    });

    testWidgets('with no camera or gallery behind the buttons, tapping them is harmless', (
      tester,
    ) async {
      // The test host has no camera or gallery plugin. What a real picker
      // does (permission prompts, cancel, denial) needs a device.
      final store = _store();
      await _open(tester, store);
      for (final label in ['Take Photo', 'Gallery']) {
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: label);
      }
      expect(find.text('Snap & Analyze Meal Photo'), findsOneWidget);
      expect(store.allMeals, isEmpty);
    });
  });

  group('with a photo', () {
    final photo = Uint8List.fromList(img.encodeJpg(noisyImage(64, 48)));

    testWidgets('no hosted service and no key: the offline estimate is labelled as such', (
      tester,
    ) async {
      final store = _store(visionClient: fixedClient(503, '{}'));
      await _open(tester, store, photo: photo);
      await _waitFor(tester, find.text('Offline Color Estimate · No Gemini Key Active'));
      expect(find.text('Offline Color Estimate · No Gemini Key Active'), findsOneWidget);
      expect(find.textContaining('kcal to Lunch'), findsOneWidget);
    });

    testWidgets('a rejected personal key shows the error and still offers an estimate', (
      tester,
    ) async {
      final client = MockClient((r) async {
        if (r.url.host.contains('googleapis')) {
          return http.Response(jsonEncode({'error': {'message': 'API key not valid.'}}), 400);
        }
        return http.Response('{}', 503);
      });
      final store = _store(visionClient: client, key: fakeKey);
      await store.initialize();
      await _open(tester, store, photo: photo);
      await _waitFor(tester, find.text('Gemini Vision Error · Showing Offline Estimate'));
      expect(find.text('Gemini Vision Error · Showing Offline Estimate'), findsOneWidget);
      expect(find.textContaining('HTTP 400'), findsWidgets);
      expect(find.textContaining(fakeKey), findsNothing);
    });

    testWidgets('a hosted answer fills the form, and the photo is saved with the entry', (
      tester,
    ) async {
      final store = _store(
        visionClient: fixedClient(200, {...sampleAnalysis(), 'analyzer': 'gemini-vision'}),
      );
      final host = await _open(tester, store, photo: photo, hint: 'lunch.jpg');
      await _waitFor(tester, find.textContaining('Gemini Vision · gemini-2.5-flash · HIGH'));
      expect(find.text('Log 600 kcal to Lunch'), findsOneWidget);
      await tester.tap(find.text('Log 600 kcal to Lunch'));
      await tester.pumpAndSettle();

      final e = store.selectedDayMeals.single;
      expect(e.foodName, 'Sample Curry');
      expect(e.source, FoodSource.photo);
      expect(e.calories, 600);
      expect(e.photoDataUrl, startsWith('data:image/jpeg;base64,'));
      expect(InputSanitizer.sanitizePhotoDataUrl(e.photoDataUrl), e.photoDataUrl);
      expect(e.toMap()['photoDataUrl'], e.photoDataUrl);
      expect(host.result!.mealType, MealType.lunch);
    });

    testWidgets('editing the numbers after analysis logs the edited numbers', (tester) async {
      final store = _store(
        visionClient: fixedClient(200, {...sampleAnalysis(), 'analyzer': 'gemini-vision'}),
      );
      await _open(tester, store, photo: photo);
      await _waitFor(tester, find.text('Log 600 kcal to Lunch'));
      await tester.enterText(_field('Calories (kcal)'), '450');
      await tester.pump();
      await tester.tap(find.text('Log 450 kcal to Lunch'));
      await tester.pumpAndSettle();
      expect(store.selectedDayMeals.single.calories, 450);
    });

    testWidgets('bytes that are not an image still let the meal be logged by hand', (
      tester,
    ) async {
      final store = _store(visionClient: fixedClient(503, '{}'));
      await _open(tester, store, photo: Uint8List.fromList(utf8.encode('this is not a photo')));
      await _waitFor(tester, find.textContaining('kcal to Lunch'));
      expect(tester.takeException(), isNull);
      await tester.enterText(_field(_dishLabel), 'Typed Meal');
      await tester.pump();
      await tester.tap(find.textContaining('kcal to Lunch'));
      await tester.pumpAndSettle();
      expect(store.selectedDayMeals.single.foodName, 'Typed Meal');
    });
  });
}
