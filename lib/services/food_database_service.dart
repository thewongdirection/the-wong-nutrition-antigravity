import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/sg_food_id_catalog.dart';
import '../models/nutrition_models.dart';

class BarcodeLookupResult {
  const BarcodeLookupResult({
    this.item,
    this.error,
    this.fromCache = false,
  });

  final FoodItem? item;
  final String? error;
  final bool fromCache;
}

class FoodDatabaseService {
  FoodDatabaseService({http.Client? client, String? webBaseUrl})
      : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _webBaseUrl = webBaseUrl ?? '';

  final http.Client _client;
  final bool _ownsClient;
  final String _webBaseUrl;

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  static const Duration _timeout = Duration(seconds: 8);
  static const Map<String, String> _offHeaders = {
    'User-Agent':
        'TheWongNutrition/1.0 (https://github.com/thewongdirection/the-wong-nutrition-antigravity)',
    'Accept': 'application/json',
  };

  static const List<({String barcode, String label})> sampleBarcodes = [
    (barcode: '8888021200018', label: 'Pokka Jasmine Green Tea'),
    (barcode: '8888010101500', label: "Yeo's Chrysanthemum Tea"),
    (barcode: '9556001215064', label: 'Milo Activ-Go'),
    (barcode: '7622210449283', label: 'Oreo Original Cookies'),
    (barcode: '3017620422003', label: 'Nutella Hazelnut Spread'),
  ];

  /// Instant offline search across saved foods + HPB SG FoodID catalog.
  List<FoodItem> searchLocal({
    required String query,
    required List<FoodItem> savedFoods,
    FoodSource? sourceFilter,
  }) {
    final q = query.trim().toLowerCase();
    final results = <FoodItem>[];

    if (sourceFilter == null || sourceFilter == FoodSource.custom) {
      results.addAll(_filterItems(savedFoods, q));
    }
    if (sourceFilter == null || sourceFilter == FoodSource.sgFoodId) {
      results.addAll(SgFoodIdCatalog.search(q));
    }

    final seen = <String>{};
    return results.where((item) {
      final key = '${item.name.toLowerCase()}|${item.barcode}';
      return seen.add(key);
    }).toList();
  }

  /// Keeps the first item of each id, in order. A product's id comes from its
  /// barcode (or its name when it has none), so this also drops repeats of
  /// the same product within one answer.
  static List<FoodItem> distinctById(Iterable<FoodItem> items) {
    final seen = <String>{};
    return items.where((item) => seen.add(item.id)).toList();
  }

  /// Live search against Open Food Facts (Singapore-prioritized + global fallback).
  Future<List<FoodItem>> searchOpenFoodFacts(
    String query, {
    bool prioritizeSingapore = true,
  }) async {
    final cleaned = InputSanitizer.cleanText(query, maxLength: 100);
    if (cleaned.length < 2) return const [];

    try {
      final sgItems = prioritizeSingapore
          ? await _fetchOffSearch(cleaned, sgOnly: true)
          : <FoodItem>[];
      if (sgItems.length >= 6) return distinctById(sgItems);

      final globalItems = await _fetchOffSearch(cleaned, sgOnly: false);
      return distinctById([...sgItems, ...globalItems]).take(20).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Looks up a barcode first in user's synced saved foods, then live Open Food Facts v2 API.
  Future<BarcodeLookupResult> lookupBarcode(
    String rawBarcode, {
    required List<FoodItem> savedFoods,
  }) async {
    final barcode = InputSanitizer.sanitizeBarcode(rawBarcode);
    if (barcode.isEmpty) {
      return const BarcodeLookupResult(
        error: 'Enter a valid barcode (4–64 alphanumeric digits).',
      );
    }

    for (final cached in savedFoods) {
      if (cached.barcode == barcode) {
        return BarcodeLookupResult(item: cached, fromCache: true);
      }
    }

    try {
      final uri = kIsWeb
          ? Uri.parse('$_webBaseUrl/api/food/barcode/${Uri.encodeComponent(barcode)}')
          : Uri.https(
              'world.openfoodfacts.org',
              '/api/v2/product/$barcode.json',
              {
                'fields':
                    'code,product_name,brands,serving_size,serving_quantity,nutriments,nutriscore_grade,categories_tags',
              },
            );

      final response = await _client
          .get(
            uri,
            headers: kIsWeb ? const {'Accept': 'application/json'} : _offHeaders,
          )
          .timeout(_timeout);

      if (response.statusCode != 200) {
        return BarcodeLookupResult(
          error: 'Barcode lookup unavailable (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const BarcodeLookupResult(
          error: 'Unexpected nutrition database response.',
        );
      }

      final product = decoded['product'];
      if (decoded['status'] != 1 || product is! Map<String, dynamic>) {
        return BarcodeLookupResult(
          error:
              'No product found for barcode $barcode. You can add it as a custom food.',
        );
      }

      final item = parseOpenFoodFactsProduct(product, fallbackBarcode: barcode);
      if (item == null) {
        return BarcodeLookupResult(
          error:
              'Product $barcode is missing nutrition values. Add it manually instead.',
        );
      }
      return BarcodeLookupResult(item: item);
    } catch (_) {
      return const BarcodeLookupResult(
        error:
            'Could not reach Open Food Facts right now. Check connection or add manually.',
      );
    }
  }

  Future<List<FoodItem>> _fetchOffSearch(
    String query, {
    required bool sgOnly,
  }) async {
    final uri = kIsWeb
        ? Uri.parse(
            '$_webBaseUrl/api/food/search?q=${Uri.encodeQueryComponent(query)}&sg=${sgOnly ? '1' : '0'}',
          )
        : Uri.https(
            'world.openfoodfacts.org',
            '/cgi/search.pl',
            {
              'search_terms': query,
              'search_simple': '1',
              'action': 'process',
              'json': '1',
              'page_size': '15',
              'fields':
                  'code,product_name,brands,serving_size,serving_quantity,nutriments,nutriscore_grade,categories_tags',
              if (sgOnly) 'countries_tags_en': 'singapore',
            },
          );

    final response = await _client
        .get(
          uri,
          headers: kIsWeb ? const {'Accept': 'application/json'} : _offHeaders,
        )
        .timeout(_timeout);
    if (response.statusCode != 200) return const [];

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) return const [];
    final rawList = decoded['products'];
    if (rawList is! List) return const [];

    final items = <FoodItem>[];
    for (final raw in rawList) {
      if (raw is Map<String, dynamic>) {
        final parsed = parseOpenFoodFactsProduct(raw);
        if (parsed != null) items.add(parsed);
      }
    }
    return items;
  }

  static FoodItem? parseOpenFoodFactsProduct(
    Map<String, dynamic> product, {
    String fallbackBarcode = '',
  }) {
    final name = InputSanitizer.cleanText(
      InputSanitizer.safeString(product['product_name']),
      maxLength: 160,
    );
    if (name.isEmpty) return null;

    final nutriments = product['nutriments'];
    if (nutriments is! Map) return null;

    double? readNum(List<String> keys) {
      for (final k in keys) {
        final v = nutriments[k];
        if (v is num && !v.isNaN && !v.isInfinite) return v.toDouble();
        if (v is String) {
          final parsed = double.tryParse(v);
          if (parsed != null && !parsed.isNaN && !parsed.isInfinite) {
            return parsed;
          }
        }
      }
      return null;
    }

    final rawServingGrams = product['serving_quantity'];
    final parsedServing = rawServingGrams is num
        ? rawServingGrams.toDouble()
        : (rawServingGrams is String ? double.tryParse(rawServingGrams) : null);
    final servingGrams = InputSanitizer.clampDouble(
      parsedServing,
      1,
      5000,
      fallback: 100,
    );
    final hasServingValues = readNum(['energy-kcal_serving']) != null;
    final scaleFactor = servingGrams / 100.0;

    double pickNutrient(String servingKey, List<String> per100Keys) {
      if (hasServingValues) {
        final direct = readNum([servingKey]);
        if (direct != null) return direct;
        final per100 = readNum(per100Keys);
        if (per100 != null) return per100 * scaleFactor;
        return 0;
      }
      return readNum(per100Keys) ?? 0;
    }

    final kcal = hasServingValues
        ? (readNum(['energy-kcal_serving']) ?? 0)
        : (readNum(['energy-kcal_100g', 'energy-kcal']) ??
            ((readNum(['energy_100g']) ?? 0) / 4.184));
    final protein = pickNutrient('proteins_serving', ['proteins_100g', 'proteins']);
    final carbs = pickNutrient('carbohydrates_serving', ['carbohydrates_100g', 'carbohydrates']);
    final fat = pickNutrient('fat_serving', ['fat_100g', 'fat']);
    final fiber = pickNutrient('fiber_serving', ['fiber_100g']);
    final sugar = pickNutrient('sugars_serving', ['sugars_100g']);
    final sodiumGrams = pickNutrient('sodium_serving', ['sodium_100g']);

    final ownCode = InputSanitizer.sanitizeBarcode(product['code']?.toString());
    final barcode =
        ownCode.isNotEmpty ? ownCode : InputSanitizer.sanitizeBarcode(fallbackBarcode);
    final brand = InputSanitizer.cleanText(
      InputSanitizer.safeString(product['brands']),
      maxLength: 120,
      fallback: 'Open Food Facts',
    );
    final servingLabel = hasServingValues
        ? InputSanitizer.cleanText(
            InputSanitizer.safeString(product['serving_size']),
            maxLength: 80,
            fallback: '1 serving (${servingGrams.round()}g)',
          )
        : '100g';
    final nutriGrade = InputSanitizer.cleanText(
      InputSanitizer.safeString(product['nutriscore_grade'])?.toUpperCase(),
      maxLength: 2,
    );

    return FoodItem(
      id: 'off_${barcode.isNotEmpty ? barcode : name.hashCode}',
      name: name,
      brand: brand,
      barcode: barcode,
      source: FoodSource.openFoodFacts,
      category: 'Packaged Food',
      servingLabel: servingLabel,
      servingGrams: hasServingValues ? servingGrams : 100,
      calories: InputSanitizer.clampDouble(kcal, 0, 10000),
      proteinG: InputSanitizer.clampDouble(protein, 0, 1000),
      carbsG: InputSanitizer.clampDouble(carbs, 0, 2000),
      fatG: InputSanitizer.clampDouble(fat, 0, 1000),
      fiberG: InputSanitizer.clampDouble(fiber, 0, 300),
      sugarG: InputSanitizer.clampDouble(sugar, 0, 500),
      sodiumMg: InputSanitizer.clampDouble(sodiumGrams * 1000, 0, 30000),
      nutriGrade: ['A', 'B', 'C', 'D', 'E'].contains(nutriGrade) ? nutriGrade : '',
    );
  }

  List<FoodItem> _filterItems(List<FoodItem> list, String query) {
    if (query.isEmpty) return list;
    final tokens = query.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    return list.where((item) {
      final hay = '${item.name} ${item.brand} ${item.barcode} ${item.category}'.toLowerCase();
      return tokens.every(hay.contains);
    }).toList();
  }
}
