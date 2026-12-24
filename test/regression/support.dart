// Shared helpers for the regression suite. Sample data only: nothing here is
// a real person, a real photo or a real credential.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/main.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/food_database_service.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/meal_photo_analyzer.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

/// An obviously fake key for tests that need "a key was saved".
const String fakeKey = 'test-key-not-real';

/// A base URL that can never resolve; tests never reach the network anyway
/// because every client is a [MockClient].
const String fakeBaseUrl = 'https://regression.invalid';

/// A sample food with round numbers that are easy to reason about.
FoodItem sampleFood({
  String id = 'sample_food',
  String name = 'Sample Bowl',
  String brand = 'Sample Brand',
  String barcode = '',
  FoodSource source = FoodSource.custom,
  String servingLabel = '1 bowl',
  double calories = 400,
  double proteinG = 20,
  double carbsG = 50,
  double fatG = 10,
  double fiberG = 0,
  double sugarG = 0,
  double sodiumMg = 0,
}) => FoodItem(
  id: id,
  name: name,
  brand: brand,
  barcode: barcode,
  source: source,
  servingLabel: servingLabel,
  calories: calories,
  proteinG: proteinG,
  carbsG: carbsG,
  fatG: fatG,
  fiberG: fiberG,
  sugarG: sugarG,
  sodiumMg: sodiumMg,
);

/// A sample logged meal.
MealEntry sampleEntry({
  String id = 'e1',
  String dateKey = '2026-03-10',
  MealType mealType = MealType.lunch,
  String foodName = 'Sample Bowl',
  double servings = 1,
  double calories = 400,
  double proteinG = 20,
  double carbsG = 50,
  double fatG = 10,
  String photoDataUrl = '',
  FoodSource source = FoodSource.custom,
}) => MealEntry(
  id: id,
  ownerId: 'local',
  dateKey: dateKey,
  mealType: mealType,
  foodName: foodName,
  source: source,
  servingLabel: '1 bowl',
  servings: servings,
  calories: calories,
  proteinG: proteinG,
  carbsG: carbsG,
  fatG: fatG,
  photoDataUrl: photoDataUrl,
  loggedAt: '${dateKey}T12:00:00.000Z',
);

/// A client that fails the test if anything tries to use it.
http.Client forbiddenClient() => MockClient((request) async {
  fail('Unexpected HTTP request to ${request.url.host}${request.url.path}');
});

/// A client that answers every request with [status] and [body], and records
/// each request in [log].
http.Client fixedClient(
  int status,
  Object body, {
  List<http.Request>? log,
}) => MockClient((request) async {
  log?.add(request);
  return http.Response(
    body is String ? body : jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
});

/// A store with cloud sync off and every network client faked.
NutritionStore localStore({
  http.Client? foodClient,
  http.Client? visionClient,
  LocalSecretStore? secrets,
}) => NutritionStore(
  enableFirebase: false,
  foodDb: FoodDatabaseService(client: foodClient ?? forbiddenClient()),
  photoAnalyzer: MealPhotoAnalyzerService(
    client: visionClient ?? fixedClient(503, '{}'),
    apiBaseUrl: fakeBaseUrl,
    secretStore: secrets ?? MemorySecretStore(),
  ),
);

/// Sets the test window to [size] in dp and restores it afterwards.
void setWindow(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Pumps the whole app with the phone settings a test asks for.
Future<void> pumpApp(
  WidgetTester tester,
  NutritionStore store, {
  Size size = const Size(412, 915),
  Brightness brightness = Brightness.dark,
  double textScale = 1.0,
  bool reduceMotion = false,
  bool settle = true,
}) async {
  setWindow(tester, size);
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  if (reduceMotion) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
  }
  await tester.pumpWidget(
    TheWongNutritionApp(store: store, useGoogleFonts: false),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

/// Opens one of the four tabs by its label, on the bar or the rail.
Future<void> openTab(WidgetTester tester, String label) async {
  final onBar = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  final onRail = find.descendant(
    of: find.byType(NavigationRail),
    matching: find.text(label),
  );
  await tester.tap(onBar.evaluate().isNotEmpty ? onBar : onRail.first);
  await tester.pumpAndSettle();
}

/// Opens (or closes) a Today meal group by tapping its header. Groups with
/// food start closed, showing a one-line preview instead of their cards.
Future<void> toggleMealGroup(WidgetTester tester, String mealLabel) async {
  await tester.tap(find.text(mealLabel));
  await tester.pumpAndSettle();
}

/// Collects every exception the framework reports until the test ends, so a
/// test can make several checks and then assert that none was thrown.
List<Object> takeAllExceptions(WidgetTester tester) {
  final errors = <Object>[];
  Object? error;
  while ((error = tester.takeException()) != null) {
    errors.add(error!);
  }
  return errors;
}

/// A tiny solid-colour PNG generated in code.
Uint8List tinyPng({int width = 4, int height = 4, int r = 200, int g = 60, int b = 40}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodePng(image));
}

/// A noisy image that compresses badly, generated in code from a fixed seed.
img.Image noisyImage(int width, int height, {int seed = 7}) {
  final image = img.Image(width: width, height: height);
  var state = seed;
  for (final pixel in image) {
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    pixel
      ..r = state & 0xff
      ..g = (state >> 8) & 0xff
      ..b = (state >> 16) & 0xff;
  }
  return image;
}

/// A minimal Gemini `generateContent` answer whose only part is [text].
Map<String, dynamic> geminiAnswer(String text, {bool thought = false}) => {
  'candidates': [
    {
      'content': {
        'parts': [
          {'text': text, if (thought) 'thought': true},
        ],
      },
    },
  ],
};

/// A well-formed meal analysis as the vision model is asked to return it.
Map<String, dynamic> sampleAnalysis({String dishName = 'Sample Curry'}) => {
  'dishName': dishName,
  'servingLabel': '1 plate',
  'confidence': 'high',
  'calories': 600,
  'proteinG': 30,
  'carbsG': 70,
  'fatG': 20,
  'items': [
    {
      'name': 'Rice',
      'portion': '1 cup',
      'calories': 200,
      'proteinG': 4,
      'carbsG': 45,
      'fatG': 0,
    },
  ],
};

/// An Open Food Facts product as the v2 API returns it.
Map<String, dynamic> offProduct({
  String code = '1234567890123',
  String name = 'Sample Crackers',
  Map<String, dynamic>? nutriments,
  Object? servingQuantity,
  String? servingSize,
  String? brands = 'Sample Brand',
  String? grade,
}) => {
  'code': code,
  'product_name': name,
  'brands': ?brands,
  'serving_quantity': ?servingQuantity,
  'serving_size': ?servingSize,
  'nutriscore_grade': ?grade,
  'nutriments':
      nutriments ??
      {
        'energy-kcal_100g': 450,
        'proteins_100g': 9,
        'carbohydrates_100g': 70,
        'fat_100g': 15,
      },
};
