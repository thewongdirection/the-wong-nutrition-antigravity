import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/sg_food_id_catalog.dart';
import '../models/nutrition_models.dart';
import 'local_key_storage.dart';

String _cleanSingleLine(String? input, {int maxLength = 160, String fallback = ''}) {
  final raw = (input ?? '')
      .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (raw.isEmpty) return fallback;
  return raw.length > maxLength ? raw.substring(0, maxLength) : raw;
}

/// Single detected ingredient or component inside an analyzed meal photo.
class AnalyzedMealComponent {
  const AnalyzedMealComponent({
    required this.name,
    required this.portion,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  final String name;
  final String portion;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;

  factory AnalyzedMealComponent.fromJson(Map<String, dynamic> map) {
    return AnalyzedMealComponent(
      name: _cleanSingleLine(
        map['name']?.toString(),
        maxLength: 80,
        fallback: 'Ingredient',
      ),
      portion: _cleanSingleLine(
        map['portion']?.toString(),
        maxLength: 40,
        fallback: '1 portion',
      ),
      calories: InputSanitizer.clampDouble(InputSanitizer.safeNum(map['calories']), 0, 5000),
      proteinG: InputSanitizer.clampDouble(InputSanitizer.safeNum(map['proteinG']), 0, 500),
      carbsG: InputSanitizer.clampDouble(InputSanitizer.safeNum(map['carbsG']), 0, 1000),
      fatG: InputSanitizer.clampDouble(InputSanitizer.safeNum(map['fatG']), 0, 500),
    );
  }
}

/// Structured output returned by automatic meal photo analysis.
class MealPhotoAnalysisResult {
  const MealPhotoAnalysisResult({
    required this.dishName,
    required this.servingLabel,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.confidence,
    required this.analyzerMode,
    required this.sourceLabel,
    this.modelUsed = '',
    this.diagnosticMessage,
    this.items = const [],
    this.visualCues = const [],
    this.alternatives = const [],
    this.notes = '',
  });

  final String dishName;
  final String servingLabel;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;

  /// 'high', 'medium', or 'low'
  final String confidence;

  /// 'gemini-vision' (cloud AI) or 'on-device-visual' (local pixel + SG FoodID match)
  final String analyzerMode;
  final String sourceLabel;

  /// Exact model ID used (e.g., 'gemini-2.5-flash') when Cloud AI succeeded.
  final String modelUsed;

  /// Safe user-facing reason when Gemini Vision failed and fell back to local estimate.
  final String? diagnosticMessage;
  final List<AnalyzedMealComponent> items;
  final List<String> visualCues;
  final List<FoodItem> alternatives;
  final String notes;

  bool get isCloudAi => analyzerMode == 'gemini-vision';

  /// Parses & sanitizes a JSON response from Gemini Vision or `/api/food/analyze-photo`.
  factory MealPhotoAnalysisResult.fromAiJson(
    Map<String, dynamic> map, {
    String modelUsed = 'gemini-2.5-flash',
    List<FoodItem> fallbackAlternatives = const [],
  }) {
    final dishName = _cleanSingleLine(
      map['dishName']?.toString(),
      maxLength: 160,
      fallback: 'Analyzed Meal',
    );
    final servingLabel = _cleanSingleLine(
      map['servingLabel']?.toString(),
      maxLength: 80,
      fallback: '1 serving',
    );
    final rawConf = (map['confidence']?.toString() ?? 'medium').toLowerCase();
    final confidence = const {'high', 'medium', 'low'}.contains(rawConf)
        ? rawConf
        : 'medium';

    final rawItems = map['items'];
    final items = <AnalyzedMealComponent>[];
    if (rawItems is List) {
      for (final entry in rawItems.take(10)) {
        if (entry is Map) {
          items.add(
            AnalyzedMealComponent.fromJson(Map<String, dynamic>.from(entry)),
          );
        }
      }
    }

    final sgMatches = SgFoodIdCatalog.search(dishName);
    final mergedAlts = <FoodItem>[
      ...sgMatches.take(4),
      ...fallbackAlternatives.where(
        (f) => !sgMatches.any((m) => m.id == f.id),
      ),
    ].take(6).toList();

    final resolvedModel = _cleanSingleLine(
      map['modelUsed']?.toString(),
      maxLength: 60,
      fallback: modelUsed,
    );

    return MealPhotoAnalysisResult(
      dishName: dishName,
      servingLabel: servingLabel,
      calories: InputSanitizer.clampDouble(InputSanitizer.safeNum(map['calories']), 0, 10000),
      proteinG: InputSanitizer.clampDouble(InputSanitizer.safeNum(map['proteinG']), 0, 1000),
      carbsG: InputSanitizer.clampDouble(InputSanitizer.safeNum(map['carbsG']), 0, 2000),
      fatG: InputSanitizer.clampDouble(InputSanitizer.safeNum(map['fatG']), 0, 1000),
      confidence: confidence,
      analyzerMode: 'gemini-vision',
      modelUsed: resolvedModel,
      sourceLabel: sgMatches.isNotEmpty
          ? 'Gemini Vision ($resolvedModel) · HPB SG FoodID'
          : 'Gemini Vision ($resolvedModel)',
      items: items,
      visualCues: items.map((e) => '${e.name} (${e.calories.round()} kcal)').toList(),
      alternatives: mergedAlts,
      notes: _cleanSingleLine(
        map['notes']?.toString(),
        maxLength: 240,
      ),
    );
  }
}

/// Visual color/texture signature extracted from a meal photo's pixels.
class VisualPlateSignature {
  const VisualPlateSignature({
    required this.greenRatio,
    required this.warmAmberRatio,
    required this.redSpiceRatio,
    required this.brightStarchRatio,
    required this.darkRoastRatio,
    required this.avgBrightness,
  });

  final double greenRatio;
  final double warmAmberRatio;
  final double redSpiceRatio;
  final double brightStarchRatio;
  final double darkRoastRatio;
  final double avgBrightness;

  List<String> describeCues() {
    final cues = <String>[];
    if (brightStarchRatio >= 0.20) cues.add('Rice / noodle / dairy tones');
    if (greenRatio >= 0.12) cues.add('Leafy greens / vegetables');
    if (warmAmberRatio >= 0.18) cues.add('Golden grilled / savoury protein');
    if (redSpiceRatio >= 0.10) cues.add('Spiced / chili / tomato sauce');
    if (darkRoastRatio >= 0.25) cues.add('Roasted / dark sauce / beverage');
    if (cues.isEmpty) cues.add('Balanced mixed plate');
    return cues;
  }

  /// Extracts a compact visual signature from RGBA pixel buffer.
  factory VisualPlateSignature.fromRgbaBytes(Uint8List rgba) {
    if (rgba.length < 4) {
      return const VisualPlateSignature(
        greenRatio: 0,
        warmAmberRatio: 0,
        redSpiceRatio: 0,
        brightStarchRatio: 0,
        darkRoastRatio: 0,
        avgBrightness: 0.5,
      );
    }
    int total = 0;
    int green = 0;
    int warmAmber = 0;
    int redSpice = 0;
    int brightStarch = 0;
    int darkRoast = 0;
    double lumaSum = 0;

    for (int i = 0; i + 3 < rgba.length; i += 4) {
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      final a = rgba[i + 3];
      if (a < 32) continue;

      total++;
      final luma = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
      lumaSum += luma;

      if (g > r + 15 && g > b + 15 && g > 65) {
        green++;
      } else if (r > 140 && r > g + 35 && r > b + 45) {
        redSpice++;
      } else if (r > 135 && g > 85 && g < r + 10 && b < g - 20) {
        warmAmber++;
      } else if (r > 195 && g > 190 && b > 175 && (r - b).abs() < 35) {
        brightStarch++;
      } else if (luma < 0.26) {
        darkRoast++;
      }
    }

    if (total == 0) {
      return const VisualPlateSignature(
        greenRatio: 0,
        warmAmberRatio: 0,
        redSpiceRatio: 0,
        brightStarchRatio: 0,
        darkRoastRatio: 0,
        avgBrightness: 0.5,
      );
    }

    return VisualPlateSignature(
      greenRatio: green / total,
      warmAmberRatio: warmAmber / total,
      redSpiceRatio: redSpice / total,
      brightStarchRatio: brightStarch / total,
      darkRoastRatio: darkRoast / total,
      avgBrightness: lumaSum / total,
    );
  }
}

/// Automatically identifies meals & nutritional values from captured photos.
///
/// Pipeline:
/// 1. Hosted Cloud Vision API (`POST /api/food/analyze-photo`) when server key is configured.
/// 2. User-provided Gemini API Key (stored strictly in encrypted local device storage) with
///    structured JSON schema, thinking-part filtering, and multi-model fallback.
/// 3. On-device pixel signature + HPB SG FoodID fallback (with explicit diagnostic reporting).
class MealPhotoAnalyzerService {
  MealPhotoAnalyzerService({
    http.Client? client,
    String? apiBaseUrl,
    LocalSecretStore? secretStore,
  })  : _ownsClient = client == null,
        _client = client ?? http.Client(),
        _apiBaseUrl = apiBaseUrl ?? _defaultBaseUrl(),
        _secretStore = secretStore ?? SecureLocalSecretStore();

  /// Ordered Gemini multimodal models tried automatically if a model returns 404/429/503.
  static const List<String> geminiModelChain = [
    'gemini-2.5-flash',
    'gemini-3.5-flash-lite',
    'gemini-2.5-flash-lite',
  ];

  static const Map<String, dynamic> _mealResponseSchema = {
    'type': 'OBJECT',
    'properties': {
      'dishName': {'type': 'STRING'},
      'servingLabel': {'type': 'STRING'},
      'confidence': {
        'type': 'STRING',
        'enum': ['high', 'medium', 'low'],
      },
      'calories': {'type': 'NUMBER'},
      'proteinG': {'type': 'NUMBER'},
      'carbsG': {'type': 'NUMBER'},
      'fatG': {'type': 'NUMBER'},
      'notes': {'type': 'STRING'},
      'items': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'name': {'type': 'STRING'},
            'portion': {'type': 'STRING'},
            'calories': {'type': 'NUMBER'},
            'proteinG': {'type': 'NUMBER'},
            'carbsG': {'type': 'NUMBER'},
            'fatG': {'type': 'NUMBER'},
          },
          'required': ['name', 'portion', 'calories', 'proteinG', 'carbsG', 'fatG'],
        },
      },
    },
    'required': [
      'dishName',
      'servingLabel',
      'confidence',
      'calories',
      'proteinG',
      'carbsG',
      'fatG',
      'items',
    ],
  };

  final bool _ownsClient;
  final http.Client _client;
  final String _apiBaseUrl;
  final LocalSecretStore _secretStore;

  /// Optional user Gemini API key stored strictly locally on-device (Android Keystore /
  /// iOS Keychain / encrypted browser storage). Never serialized to Firestore or logs.
  String _userGeminiApiKey = '';

  String get userGeminiApiKey => _userGeminiApiKey;
  bool get hasUserGeminiKey => _userGeminiApiKey.trim().isNotEmpty;

  /// Loads any previously saved local Gemini API key on app startup.
  Future<void> loadSavedGeminiKey() async {
    final stored = await _secretStore.readGeminiKey();
    if (stored.isNotEmpty) {
      setUserGeminiApiKey(stored);
    }
  }

  /// Sets or clears the in-memory Gemini API key. Returns `false` if malformed.
  bool setUserGeminiApiKey(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      _userGeminiApiKey = '';
      return true;
    }
    if (trimmed.length > 128 || RegExp(r'[\s\x00-\x1F\x7F]').hasMatch(trimmed)) {
      return false;
    }
    _userGeminiApiKey = trimmed;
    return true;
  }

  /// Validates and persists (or clears) the Gemini API key in encrypted local device storage.
  Future<bool> saveUserGeminiApiKey(String key) async {
    if (!setUserGeminiApiKey(key)) return false;
    if (_userGeminiApiKey.isEmpty) {
      await _secretStore.deleteGeminiKey();
    } else {
      await _secretStore.writeGeminiKey(_userGeminiApiKey);
    }
    return true;
  }

  /// Wipes both in-memory and locally stored Gemini API key (e.g., on explicit sign-out).
  Future<void> clearSavedGeminiKey() async {
    _userGeminiApiKey = '';
    await _secretStore.deleteGeminiKey();
  }

  void dispose() {
    _userGeminiApiKey = '';
    if (_ownsClient) {
      _client.close();
    }
  }

  static String _defaultBaseUrl() {
    if (kIsWeb && Uri.base.hasAuthority) {
      return Uri.base.origin;
    }
    return 'https://the-wong-nutrition-213156694721.asia-southeast1.run.app';
  }

  /// Verifies a Gemini API key directly against the Gemini API and returns a crisp status.
  Future<({bool ok, String message})> testGeminiApiKey(String rawKey) async {
    final apiKey = rawKey.trim();
    if (apiKey.isEmpty ||
        apiKey.length > 128 ||
        RegExp(r'[\s\x00-\x1F\x7F]').hasMatch(apiKey)) {
      return (ok: false, message: 'Invalid API key format (no spaces or line breaks).');
    }

    String lastError = 'Could not reach Gemini API.';
    for (final model in geminiModelChain) {
      try {
        final uri = Uri.https(
          'generativelanguage.googleapis.com',
          '/v1beta/models/$model:generateContent',
        );
        final response = await _client
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': apiKey,
              },
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': 'Reply with OK'},
                    ],
                  },
                ],
                'generationConfig': {'maxOutputTokens': 8},
              }),
            )
            .timeout(const Duration(seconds: 12));

        if (response.statusCode == 200) {
          return (ok: true, message: 'Connected! Gemini Vision ready ($model).');
        }
        lastError = _formatGeminiHttpError(response.statusCode, response.body);
        if (response.statusCode == 400 || response.statusCode == 401 || response.statusCode == 403) {
          return (ok: false, message: lastError);
        }
      } catch (err) {
        lastError = _formatNetworkError(err);
      }
    }
    return (ok: false, message: lastError);
  }

  /// Runs automatic multi-tier analysis on captured [imageBytes].
  Future<MealPhotoAnalysisResult> analyzePhoto({
    required Uint8List imageBytes,
    required MealType mealType,
    String mimeType = 'image/jpeg',
    String filenameHint = '',
    String? idToken,
  }) async {
    final safeMime = _normalizeMime(mimeType);
    final base64Image = base64Encode(imageBytes);

    // Compute local candidates first so even AI results have HPB SG FoodID alternatives ready.
    final localResult = await analyzeLocally(
      imageBytes: imageBytes,
      mealType: mealType,
      filenameHint: filenameHint,
    );

    String? diagnostic;

    // Tier 1A: Hosted backend Vision endpoint (/api/food/analyze-photo)
    if (base64Image.length <= 1950000) {
      final serverResult = await _tryServerAnalyze(
        base64Image: base64Image,
        mimeType: safeMime,
        mealType: mealType,
        hint: filenameHint,
        idToken: idToken,
        fallbackAlternatives: localResult.alternatives,
      );
      if (serverResult != null) return serverResult;
    }

    // Tier 1B: Direct user Gemini Vision key (when entered in Profile)
    if (hasUserGeminiKey) {
      if (base64Image.length > 4500000) {
        diagnostic = 'Photo was still too large (>3.3 MB) after compression.';
      } else {
        final direct = await _tryDirectGeminiAnalyze(
          base64Image: base64Image,
          mimeType: safeMime,
          mealType: mealType,
          apiKey: _userGeminiApiKey,
          fallbackAlternatives: localResult.alternatives,
        );
        if (direct.result != null) return direct.result!;
        diagnostic = direct.error;
      }
    }

    // Tier 2: Offline / fallback visual estimate with explicit diagnostic explanation
    return MealPhotoAnalysisResult(
      dishName: localResult.dishName,
      servingLabel: localResult.servingLabel,
      calories: localResult.calories,
      proteinG: localResult.proteinG,
      carbsG: localResult.carbsG,
      fatG: localResult.fatG,
      confidence: localResult.confidence,
      analyzerMode: localResult.analyzerMode,
      modelUsed: 'offline-color-heuristic',
      sourceLabel: localResult.sourceLabel,
      diagnosticMessage: diagnostic,
      items: localResult.items,
      visualCues: localResult.visualCues,
      alternatives: localResult.alternatives,
      notes: diagnostic != null
          ? 'Gemini Vision did not complete ($diagnostic). Showing offline estimate — verify your key in Profile → AI Meal Photo Vision.'
          : localResult.notes,
    );
  }

  Future<MealPhotoAnalysisResult?> _tryServerAnalyze({
    required String base64Image,
    required String mimeType,
    required MealType mealType,
    required String hint,
    required String? idToken,
    required List<FoodItem> fallbackAlternatives,
  }) async {
    try {
      final uri = Uri.parse('$_apiBaseUrl/api/food/analyze-photo');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (idToken != null && idToken.isNotEmpty) 'Authorization': 'Bearer $idToken',
      };
      final response = await _client
          .post(
            uri,
            headers: headers,
            body: jsonEncode({
              'imageBase64': base64Image,
              'mimeType': mimeType,
              'mealType': mealType.name,
              'hint': _cleanSingleLine(hint, maxLength: 80),
            }),
          )
          .timeout(const Duration(seconds: 18));

      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['analyzer'] != 'gemini-vision' || decoded['dishName'] == null) {
        return null;
      }
      return MealPhotoAnalysisResult.fromAiJson(
        decoded,
        fallbackAlternatives: fallbackAlternatives,
      );
    } catch (_) {
      return null;
    }
  }

  Future<({MealPhotoAnalysisResult? result, String? error})> _tryDirectGeminiAnalyze({
    required String base64Image,
    required String mimeType,
    required MealType mealType,
    required String apiKey,
    required List<FoodItem> fallbackAlternatives,
  }) async {
    final prompt =
        'You are an expert registered dietitian and visual food recognition specialist. '
        'Carefully inspect EVERY visible food and drink item in this ${mealType.label.toLowerCase()} photo. '
        'Identify the ACTUAL cuisine and exact dishes/drinks visible (whether Japanese, Western, Chinese, Korean, dessert, tea/coffee, fruit, or Singapore hawker food — do NOT guess Singapore hawker dishes unless they are genuinely shown in the photo). '
        'Only use Singapore HPB SG FoodID dish names when the meal is genuinely a Singapore hawker/kopitiam dish. '
        'Break down each distinct item visible on the tray/plate/bowl in `items` with realistic visible portion sizes, and ensure total calories/proteinG/carbsG/fatG match the sum of `items`. '
        'Return ONLY valid JSON matching the schema.';

    final payload = {
      'contents': [
        {
          'parts': [
            {'text': prompt},
            {
              'inline_data': {
                'mime_type': mimeType,
                'data': base64Image,
              },
            },
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': _mealResponseSchema,
        'temperature': 0.2,
      },
    };

    String? lastError;
    for (final model in geminiModelChain) {
      try {
        final uri = Uri.https(
          'generativelanguage.googleapis.com',
          '/v1beta/models/$model:generateContent',
        );

        final response = await _client
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': apiKey,
              },
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode != 200) {
          lastError = _formatGeminiHttpError(response.statusCode, response.body);
          // Auth/invalid key errors won't succeed on another model — surface immediately.
          if (response.statusCode == 400 ||
              response.statusCode == 401 ||
              response.statusCode == 403) {
            return (result: null, error: lastError);
          }
          continue;
        }

        final data = jsonDecode(response.body);
        final text = extractGeminiResponseText(data);
        if (text == null || text.isEmpty) {
          lastError = 'Gemini ($model) returned an empty response.';
          continue;
        }
        final parsed = parseStructuredAiText(text);
        if (parsed == null) {
          lastError = 'Gemini ($model) returned unreadable JSON.';
          continue;
        }
        return (
          result: MealPhotoAnalysisResult.fromAiJson(
            parsed,
            modelUsed: model,
            fallbackAlternatives: fallbackAlternatives,
          ),
          error: null,
        );
      } catch (err) {
        lastError = _formatNetworkError(err);
      }
    }

    return (result: null, error: lastError ?? 'Gemini Vision request failed.');
  }

  /// Extracts the final non-thought text part from a Gemini `generateContent` response.
  /// Handles Gemini 2.5 / 3 thinking models that emit `{thought: true, text: "..."}` before JSON.
  static String? extractGeminiResponseText(dynamic data) {
    if (data is! Map) return null;
    final candidates = data['candidates'];
    if (candidates is! List || candidates.isEmpty) return null;
    final first = candidates.first;
    if (first is! Map) return null;
    final content = first['content'];
    if (content is! Map) return null;
    final parts = content['parts'];
    if (parts is! List || parts.isEmpty) return null;

    String? bestNonThought;
    String? fallbackAny;
    for (final part in parts) {
      if (part is! Map) continue;
      final text = part['text']?.toString();
      if (text == null || text.trim().isEmpty) continue;
      fallbackAny = text;
      if (part['thought'] != true) {
        bestNonThought = text;
      }
    }
    return bestNonThought ?? fallbackAny;
  }

  /// Extracts a JSON map safely from model text (handling markdown fences or wrapper prose).
  static Map<String, dynamic>? parseStructuredAiText(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start >= 0 && end > start) {
        try {
          final slice = jsonDecode(cleaned.substring(start, end + 1));
          if (slice is Map<String, dynamic>) return slice;
        } catch (_) {}
      }
    }
    return null;
  }

  static String _formatGeminiHttpError(int statusCode, String body) {
    try {
      final decoded = jsonDecode(body);
      final errObj = decoded is Map ? decoded['error'] : null;
      final apiMsg = errObj is Map ? errObj['message']?.toString() : null;
      if (apiMsg != null && apiMsg.trim().isNotEmpty) {
        final scrubbed = apiMsg.replaceAll(RegExp(r'AIza[0-9A-Za-z\-_]{10,}'), '[REDACTED]');
        return 'HTTP $statusCode: ${_cleanSingleLine(scrubbed, maxLength: 110)}';
      }
    } catch (_) {}
    if (statusCode == 400 || statusCode == 403) {
      return 'HTTP $statusCode: API key rejected — check your Gemini key in Google AI Studio.';
    }
    if (statusCode == 429) {
      return 'HTTP 429: Gemini rate limit reached — wait a few seconds and retry.';
    }
    return 'HTTP $statusCode from Gemini API.';
  }

  static String _formatNetworkError(Object err) {
    final s = err.toString().toLowerCase();
    if (s.contains('timeout')) return 'Request timed out.';
    return 'Network error reaching Gemini API.';
  }

  /// On-device visual pixel analysis + HPB SG FoodID candidate ranking (100% offline capable).
  Future<MealPhotoAnalysisResult> analyzeLocally({
    required Uint8List imageBytes,
    required MealType mealType,
    String filenameHint = '',
  }) async {
    final signature = await extractSignature(imageBytes);
    final stem = filenameHint
        .replaceAll(RegExp(r'\.[^.]+$'), '')
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();

    // Score every SG FoodID item by filename hint, visual pixel profile, and meal-time prior.
    final scored = <(FoodItem, double)>[];
    final lowerStem = stem.toLowerCase();
    final hintMatchedIds = <String>{};

    for (final item in SgFoodIdCatalog.items) {
      double score = 1.0;
      final lowerName = item.name.toLowerCase();
      final meta = '${item.category} ${item.brand}'.toLowerCase();

      if (lowerStem.length >= 3 &&
          (lowerName.contains(lowerStem) ||
              lowerStem
                  .split(RegExp(r'\s+'))
                  .where((w) => w.length >= 3)
                  .any((w) => lowerName.contains(w) || meta.contains(w)))) {
        score += 10.0;
        hintMatchedIds.add(item.id);
      }

      // Meal-time priors
      switch (mealType) {
        case MealType.breakfast:
          if (meta.contains('breakfast') ||
              meta.contains('kopitiam') ||
              meta.contains('beverage') ||
              lowerName.contains('toast') ||
              lowerName.contains('egg') ||
              lowerName.contains('oat') ||
              lowerName.contains('kopi') ||
              lowerName.contains('porridge')) {
            score += 3.2;
          }
        case MealType.lunch:
        case MealType.dinner:
          if (meta.contains('hawker') ||
              meta.contains('rice') ||
              meta.contains('noodle') ||
              meta.contains('soup') ||
              meta.contains('protein') ||
              meta.contains('main')) {
            score += 2.2;
          }
        case MealType.snack:
          if (meta.contains('snack') ||
              meta.contains('drink') ||
              meta.contains('beverage') ||
              meta.contains('fruit') ||
              item.calories <= 320) {
            score += 3.0;
          }
      }

      // Visual pixel cues
      if (signature.greenRatio >= 0.12 &&
          (meta.contains('healthy') ||
              meta.contains('salad') ||
              lowerName.contains('salad') ||
              lowerName.contains('veg') ||
              lowerName.contains('yong tau foo') ||
              lowerName.contains('cai fan') ||
              lowerName.contains('thunder tea'))) {
        score += 3.4 * (1 + signature.greenRatio);
      }
      if (signature.redSpiceRatio >= 0.10 &&
          (lowerName.contains('laksa') ||
              lowerName.contains('mee siam') ||
              lowerName.contains('nasi lemak') ||
              lowerName.contains('curry') ||
              lowerName.contains('chili') ||
              lowerName.contains('mala'))) {
        score += 3.5 * (1 + signature.redSpiceRatio);
      }
      if (signature.brightStarchRatio >= 0.22 &&
          (lowerName.contains('chicken rice') ||
              lowerName.contains('fish soup') ||
              lowerName.contains('porridge') ||
              lowerName.contains('congee') ||
              lowerName.contains('yogurt') ||
              lowerName.contains('milk'))) {
        score += 2.6;
      }
      if (signature.warmAmberRatio >= 0.18 &&
          (lowerName.contains('roast') ||
              lowerName.contains('toast') ||
              lowerName.contains('prata') ||
              lowerName.contains('nasi') ||
              lowerName.contains('satay') ||
              lowerName.contains('chicken'))) {
        score += 2.5;
      }
      if (signature.darkRoastRatio >= 0.28 &&
          (lowerName.contains('kopi') ||
              lowerName.contains('char kway teow') ||
              lowerName.contains('bak kut teh') ||
              lowerName.contains('hokkien') ||
              lowerName.contains('duck'))) {
        score += 2.4;
      }

      scored.add((item, score));
    }

    scored.sort((a, b) => b.$2.compareTo(a.$2));
    final top = scored.take(6).map((e) => e.$1).toList();
    final best = top.first;
    // Only a file name that names the dish earns medium confidence; colour
    // and meal-time bonuses can add up to a high score without one.
    final matchedByHint = hintMatchedIds.contains(best.id);

    return MealPhotoAnalysisResult(
      dishName: best.name,
      servingLabel: best.servingLabel,
      calories: best.calories,
      proteinG: best.proteinG,
      carbsG: best.carbsG,
      fatG: best.fatG,
      confidence: matchedByHint ? 'medium' : 'low',
      analyzerMode: 'on-device-visual',
      modelUsed: 'offline-color-heuristic',
      sourceLabel: 'Offline Estimate · HPB SG FoodID',
      items: [
        AnalyzedMealComponent(
          name: best.name,
          portion: best.servingLabel,
          calories: best.calories,
          proteinG: best.proteinG,
          carbsG: best.carbsG,
          fatG: best.fatG,
        ),
      ],
      visualCues: signature.describeCues(),
      alternatives: top,
      notes:
          'Offline color estimate only (no Gemini Vision key active). Add your Gemini API key in Profile → AI Meal Photo Vision for true AI food recognition.',
    );
  }

  /// Decodes a downsampled 48x48 frame of [imageBytes] to compute its color signature.
  Future<VisualPlateSignature> extractSignature(Uint8List imageBytes) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        imageBytes,
        targetWidth: 48,
        targetHeight: 48,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) {
        return VisualPlateSignature.fromRgbaBytes(Uint8List(0));
      }
      return VisualPlateSignature.fromRgbaBytes(byteData.buffer.asUint8List());
    } catch (_) {
      return VisualPlateSignature.fromRgbaBytes(Uint8List(0));
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  static String _normalizeMime(String mime) {
    final lower = mime.trim().toLowerCase();
    if (lower == 'image/png' || lower == 'image/webp' || lower == 'image/jpeg') {
      return lower;
    }
    return 'image/jpeg';
  }
}
