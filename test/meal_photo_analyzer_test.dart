import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/image_thumbnail_compressor.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/meal_photo_analyzer.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/meal_photo_sheet.dart';

/// Minimal valid 1x1 PNG bytes for deterministic offline widget tests.
final Uint8List _samplePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  group('MealPhotoAnalyzerService unit & cybersecurity tests', () {
    test('VisualPlateSignature detects leafy greens, red spice, and bright starch ratios', () {
      // 4 RGBA pixels: green, red, bright white starch, dark roast
      final rgba = Uint8List.fromList([
        30, 180, 40, 255, // leafy green
        220, 40, 30, 255, // red spice
        240, 238, 225, 255, // bright starch (rice)
        20, 15, 10, 255, // dark roast
      ]);
      final sig = VisualPlateSignature.fromRgbaBytes(rgba);
      expect(sig.greenRatio, closeTo(0.25, 0.01));
      expect(sig.redSpiceRatio, closeTo(0.25, 0.01));
      expect(sig.brightStarchRatio, closeTo(0.25, 0.01));
      expect(sig.darkRoastRatio, closeTo(0.25, 0.01));
      expect(sig.describeCues(), isNotEmpty);
    });

    test('fromAiJson clamps extreme nutrition values and strips control characters', () {
      final result = MealPhotoAnalysisResult.fromAiJson({
        'dishName': 'Hainanese\u0000 Chicken\nRice',
        'servingLabel': '1 plate\t(~400g)',
        'confidence': 'EXPLOIT_VALUE',
        'calories': 999999,
        'proteinG': -50,
        'carbsG': double.infinity,
        'fatG': 5000,
        'items': [
          {
            'name': 'Steamed\rChicken',
            'portion': '150g',
            'calories': 260,
            'proteinG': 44,
            'carbsG': 0,
            'fatG': 6,
          },
        ],
      });

      expect(result.dishName, 'Hainanese Chicken Rice');
      expect(result.confidence, 'medium');
      expect(result.calories, 10000);
      expect(result.proteinG, 0);
      expect(result.carbsG, 0);
      expect(result.fatG, 1000);
      expect(result.items.length, 1);
      expect(result.items.first.name, 'Steamed Chicken');
      expect(result.isCloudAi, isTrue);
    });

    test('rejects malformed Gemini API keys containing whitespace or control chars', () {
      final analyzer = MealPhotoAnalyzerService();
      analyzer.setUserGeminiApiKey('AIzaSyBad Key\nInjected');
      expect(analyzer.hasUserGeminiKey, isFalse);

      analyzer.setUserGeminiApiKey('AIzaSyValidSessionKey123456');
      expect(analyzer.hasUserGeminiKey, isTrue);

      analyzer.setUserGeminiApiKey('');
      expect(analyzer.hasUserGeminiKey, isFalse);
    });

    test('uses hosted /api/food/analyze-photo Gemini Vision response when available', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/food/analyze-photo');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['mimeType'], 'image/png');
        expect(body['mealType'], 'lunch');
        return http.Response(
          jsonEncode({
            'analyzer': 'gemini-vision',
            'dishName': 'Hainanese Chicken Rice (Steamed)',
            'servingLabel': '1 plate (~410g)',
            'confidence': 'high',
            'calories': 540,
            'proteinG': 36,
            'carbsG': 60,
            'fatG': 16,
            'notes': 'Estimated steamed chicken breast with fragrant rice.',
            'items': [
              {
                'name': 'Steamed Chicken Breast',
                'portion': '150g',
                'calories': 250,
                'proteinG': 31,
                'carbsG': 0,
                'fatG': 7,
              },
              {
                'name': 'Chicken Rice',
                'portion': '200g',
                'calories': 290,
                'proteinG': 5,
                'carbsG': 60,
                'fatG': 9,
              },
            ],
          }),
          200,
        );
      });

      final analyzer = MealPhotoAnalyzerService(
        client: mockClient,
        apiBaseUrl: 'https://example.test',
      );
      final result = await analyzer.analyzePhoto(
        imageBytes: _samplePngBytes,
        mealType: MealType.lunch,
        mimeType: 'image/png',
      );

      expect(result.isCloudAi, isTrue);
      expect(result.confidence, 'high');
      expect(result.dishName, 'Hainanese Chicken Rice (Steamed)');
      expect(result.calories, 540);
      expect(result.proteinG, 36);
      expect(result.items.length, 2);
    });

    test('falls back cleanly to on-device SG FoodID visual analyzer when server returns unavailable', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({'analyzer': 'unavailable', 'configured': false}),
          200,
        );
      });

      final analyzer = MealPhotoAnalyzerService(
        client: mockClient,
        apiBaseUrl: 'https://example.test',
      );
      final result = await analyzer.analyzePhoto(
        imageBytes: _samplePngBytes,
        mealType: MealType.lunch,
        mimeType: 'image/png',
        filenameHint: 'laksa_lunch.png',
      );

      expect(result.isCloudAi, isFalse);
      expect(result.dishName.toLowerCase(), contains('laksa'));
      expect(result.calories, greaterThan(0));
      expect(result.alternatives, isNotEmpty);
    });

    test('safely coerces stringified LLM numbers without throwing TypeError', () {
      final result = MealPhotoAnalysisResult.fromAiJson({
        'dishName': 'Grilled Salmon Bowl',
        'calories': '610',
        'proteinG': '42.5',
        'carbsG': '55',
        'fatG': 'not-a-number',
        'items': [
          {
            'name': 'Grilled Salmon',
            'portion': '150g',
            'calories': '310',
            'proteinG': '34',
            'carbsG': '0',
            'fatG': '18',
          },
        ],
      });
      expect(result.calories, 610);
      expect(result.proteinG, 42.5);
      expect(result.carbsG, 55);
      expect(result.fatG, 0);
      expect(result.items.first.calories, 310);
    });

    test('uses Tier 1B direct Gemini Vision with x-goog-api-key header (never in URL query)', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/food/analyze-photo') {
          return http.Response(
            jsonEncode({'analyzer': 'unavailable', 'configured': false}),
            200,
          );
        }
        expect(request.url.host, 'generativelanguage.googleapis.com');
        expect(request.url.query, isEmpty);
        expect(request.headers['x-goog-api-key'], 'AIzaSySessionTestKey999');
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'dishName': 'Kaya Butter Toast & Soft-Boiled Eggs',
                        'servingLabel': '1 kopitiam set',
                        'confidence': 'high',
                        'calories': 410,
                        'proteinG': 16,
                        'carbsG': 48,
                        'fatG': 17,
                        'items': [],
                      }),
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final analyzer = MealPhotoAnalyzerService(
        client: mockClient,
        apiBaseUrl: 'https://example.test',
      );
      addTearDown(analyzer.dispose);
      expect(analyzer.setUserGeminiApiKey('AIzaSySessionTestKey999'), isTrue);

      final result = await analyzer.analyzePhoto(
        imageBytes: _samplePngBytes,
        mealType: MealType.breakfast,
        mimeType: 'image/png',
      );
      expect(result.isCloudAi, isTrue);
      expect(result.dishName, 'Kaya Butter Toast & Soft-Boiled Eggs');
      expect(result.calories, 410);
    });
  });

  group('MealPhotoSheet widget tests', () {
    testWidgets('displays direct Take Photo camera button alongside Gallery and auto-analyzes captured photo', (tester) async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'analyzer': 'gemini-vision',
            'dishName': 'Sliced Fish Soup with Bee Hoon',
            'servingLabel': '1 bowl',
            'confidence': 'high',
            'calories': 395,
            'proteinG': 29,
            'carbsG': 54,
            'fatG': 7,
            'notes': 'Clear broth with sliced batang fish and thick bee hoon.',
            'items': [
              {
                'name': 'Sliced Fish',
                'portion': '120g',
                'calories': 155,
                'proteinG': 24,
                'carbsG': 0,
                'fatG': 5,
              },
              {
                'name': 'Bee Hoon & Broth',
                'portion': '1 bowl',
                'calories': 240,
                'proteinG': 5,
                'carbsG': 54,
                'fatG': 2,
              },
            ],
          }),
          200,
        );
      });

      final store = NutritionStore(
        enableFirebase: false,
        photoAnalyzer: MealPhotoAnalyzerService(
          client: mockClient,
          apiBaseUrl: 'https://example.test',
        ),
      );
      addTearDown(store.dispose);

      // 1. Before photo capture: both Take Photo (direct camera) & Gallery buttons are visible
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(useGoogleFonts: false),
          home: Scaffold(
            body: MealPhotoSheet(
              store: store,
              initialMealType: MealType.lunch,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Take Photo'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);

      // 2. After photo capture: sheet automatically runs AI vision analysis & populates macros
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(useGoogleFonts: false),
          home: Scaffold(
            body: MealPhotoSheet(
              key: const ValueKey('captured'),
              store: store,
              initialMealType: MealType.lunch,
              initialPhotoBytes: _samplePngBytes,
            ),
          ),
        ),
      );
      // Wait deterministically for background isolate JPEG compression + native dart:ui decode
      await tester.pump();
      for (int i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.text('Gemini Vision · gemini-2.5-flash · HIGH confidence').evaluate().isNotEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();

      expect(find.text('Gemini Vision · gemini-2.5-flash · HIGH confidence'), findsOneWidget);
      expect(find.text('Sliced Fish · 155 kcal'), findsOneWidget);
      expect(find.text('Log 395 kcal to Lunch'), findsOneWidget);

      // Log the auto-analyzed meal in 1 tap
      final logBtn = find.text('Log 395 kcal to Lunch');
      await tester.ensureVisible(logBtn);
      await tester.pumpAndSettle();
      await tester.tap(logBtn);
      await tester.pumpAndSettle();

      expect(store.selectedDayMeals.length, 1);
      expect(store.selectedDayMeals.first.foodName, 'Sliced Fish Soup with Bee Hoon');
      expect(store.selectedDayMeals.first.calories, 395);
    });
  });

  group('Persistent local Gemini key & adaptive JPEG thumbnail tests', () {
    test('persists valid Gemini key in LocalSecretStore across restarts and clears on signOut', () async {
      final secretStore = MemorySecretStore();
      final firstAnalyzer = MealPhotoAnalyzerService(secretStore: secretStore);
      addTearDown(firstAnalyzer.dispose);

      expect(await firstAnalyzer.saveUserGeminiApiKey('AIzaSyPersistedKey777'), isTrue);
      expect(await secretStore.readGeminiKey(), 'AIzaSyPersistedKey777');

      // Malformed key is rejected without overwriting stored key
      expect(await firstAnalyzer.saveUserGeminiApiKey('bad key with spaces'), isFalse);
      expect(await secretStore.readGeminiKey(), 'AIzaSyPersistedKey777');

      // Fresh app instance auto-loads persisted key via NutritionStore.initialize()
      final restartedStore = NutritionStore(
        enableFirebase: false,
        photoAnalyzer: MealPhotoAnalyzerService(secretStore: secretStore),
      );
      addTearDown(restartedStore.dispose);
      await restartedStore.initialize();
      expect(restartedStore.photoAnalyzer.hasUserGeminiKey, isTrue);
      expect(restartedStore.photoAnalyzer.userGeminiApiKey, 'AIzaSyPersistedKey777');

      // Explicit signOut clears both memory and local secret store
      await restartedStore.signOut();
      expect(restartedStore.photoAnalyzer.hasUserGeminiKey, isFalse);
      expect(await secretStore.readGeminiKey(), isEmpty);
    });

    test('compresses large high-entropy PNG photo into valid <= 74 KB JPEG thumbnail and <= 550 KB analysis JPEG', () async {
      // Build a realistic noisy 900x650 PNG that starts far above the 80 KB cap
      final canvas = img.Image(width: 900, height: 650);
      for (int y = 0; y < canvas.height; y++) {
        for (int x = 0; x < canvas.width; x++) {
          final r = ((x * 13 + y * 7) ^ (x * y)) & 0xFF;
          final g = ((x * 5 + y * 17) ^ (x + y * 3)) & 0xFF;
          final b = ((x * 19 + y * 3) ^ (x * 2 + y)) & 0xFF;
          canvas.setPixelRgb(x, y, r, g, b);
        }
      }
      final largePng = Uint8List.fromList(img.encodePng(canvas));
      expect(largePng.length, greaterThan(150000));

      final analysisJpeg = await ImageThumbnailCompressor.compressForAnalysis(largePng);
      expect(analysisJpeg[0], 0xFF);
      expect(analysisJpeg[1], 0xD8);
      expect(analysisJpeg.length, lessThanOrEqualTo(ImageThumbnailCompressor.analysisMaxRawBytes));

      final compressedJpeg = await ImageThumbnailCompressor.compressToJpeg(largePng);

      // Authentic JPEG magic bytes (FF D8 FF) and strictly <= 74 KB
      expect(compressedJpeg[0], 0xFF);
      expect(compressedJpeg[1], 0xD8);
      expect(compressedJpeg[2], 0xFF);
      expect(compressedJpeg.length, lessThanOrEqualTo(ImageThumbnailCompressor.defaultMaxRawBytes));

      // Resulting data URL passes Firestore photoDataUrl sanitizer cleanly (non-empty)
      final dataUrl = 'data:image/jpeg;base64,${base64Encode(compressedJpeg)}';
      expect(InputSanitizer.sanitizePhotoDataUrl(dataUrl), isNotEmpty);
      expect(dataUrl.length, lessThanOrEqualTo(110000));
    });

    test('skips Gemini thought parts, falls back across model chain, and surfaces real HTTP errors', () async {
      // 1. Thought part in parts[0] + JSON in parts[1] + model 404 fallback
      int geminiCalls = 0;
      final fallbackClient = MockClient((request) async {
        if (request.url.path == '/api/food/analyze-photo') {
          return http.Response(jsonEncode({'analyzer': 'unavailable'}), 200);
        }
        geminiCalls++;
        if (request.url.path.contains('gemini-2.5-flash:')) {
          return http.Response(jsonEncode({'error': {'message': 'Model not found'}}), 404);
        }
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'thought': true, 'text': 'I see Japanese zenzai red bean soup with mochi and green tea.'},
                    {
                      'text': jsonEncode({
                        'dishName': 'Japanese Zenzai Red Bean Soup & Green Tea',
                        'servingLabel': '1 dessert set',
                        'confidence': 'high',
                        'calories': 295,
                        'proteinG': 7,
                        'carbsG': 62,
                        'fatG': 1.5,
                        'notes': 'Sweet red bean soup with grilled mochi and unsweetened sencha.',
                        'items': [
                          {
                            'name': 'Zenzai Red Bean Soup with Mochi',
                            'portion': '1 bowl',
                            'calories': 295,
                            'proteinG': 7,
                            'carbsG': 62,
                            'fatG': 1.5,
                          },
                          {
                            'name': 'Japanese Green Tea',
                            'portion': '1 cup',
                            'calories': 0,
                            'proteinG': 0,
                            'carbsG': 0,
                            'fatG': 0,
                          },
                        ],
                      }),
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final analyzer = MealPhotoAnalyzerService(
        client: fallbackClient,
        apiBaseUrl: 'https://example.test',
        secretStore: MemorySecretStore(),
      );
      addTearDown(analyzer.dispose);
      analyzer.setUserGeminiApiKey('AIzaSyValidTestKey123');

      final res = await analyzer.analyzePhoto(
        imageBytes: _samplePngBytes,
        mealType: MealType.snack,
        mimeType: 'image/png',
      );
      expect(geminiCalls, 2);
      expect(res.isCloudAi, isTrue);
      expect(res.modelUsed, 'gemini-3.5-flash-lite');
      expect(res.dishName, 'Japanese Zenzai Red Bean Soup & Green Tea');
      expect(res.items.length, 2);

      // 2. Invalid key (HTTP 400) surfaces diagnosticMessage clearly instead of silent failure
      final badKeyClient = MockClient((request) async {
        if (request.url.path == '/api/food/analyze-photo') {
          return http.Response(jsonEncode({'analyzer': 'unavailable'}), 200);
        }
        return http.Response(
          jsonEncode({'error': {'message': 'API key not valid. Please pass a valid API key.'}}),
          400,
        );
      });
      final badAnalyzer = MealPhotoAnalyzerService(
        client: badKeyClient,
        apiBaseUrl: 'https://example.test',
        secretStore: MemorySecretStore(),
      );
      addTearDown(badAnalyzer.dispose);
      badAnalyzer.setUserGeminiApiKey('AIzaSyInvalidKey');

      final errRes = await badAnalyzer.analyzePhoto(
        imageBytes: _samplePngBytes,
        mealType: MealType.lunch,
        mimeType: 'image/png',
      );
      expect(errRes.isCloudAi, isFalse);
      expect(errRes.diagnosticMessage, contains('HTTP 400'));
      expect(errRes.diagnosticMessage, contains('API key not valid'));

      // 3. testGeminiApiKey returns ok=false with real error message
      final ping = await badAnalyzer.testGeminiApiKey('AIzaSyInvalidKey');
      expect(ping.ok, isFalse);
      expect(ping.message, contains('HTTP 400'));
    });
  });
}
